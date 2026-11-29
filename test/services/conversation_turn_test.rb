require "test_helper"

class ConversationTurnTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  setup do
    fake_provider!
    group = Group.create!(name: "G")
    @project = Project.create!(group: group, name: "p", working_dir: Rails.root.to_s,
                               shared_instructions: "Answer in English")
    @conversation = Conversation.create!(project: @project, mode: "single", provider_key: "claude_code")
    @tool_turn = file_fixture("claude_tool_turn.jsonl").to_s
    @denied_turn = file_fixture("claude_denied_turn.jsonl").to_s
    @record = Tempfile.new("rec")
  end

  teardown { @record.close! }

  def run_turn(text, **env)
    with_fake_env({ FAKE_TRANSCRIPT: @tool_turn, FAKE_RECORD: @record.path }.merge(env)) do
      ConversationTurn.call(@conversation, text)
    end
  end

  def recorded = File.readlines(@record.path).map { |l| JSON.parse(l) }
  def claude_session = @conversation.cli_sessions.find_by(provider_key: "claude_code")

  test "start creates user message and pending assistant" do
    user, assistant = ConversationTurn.start(@conversation, "hi")
    assert_equal "user", user.role
    assert assistant.pending?
    assert @conversation.busy?
  end

  test "run stores final text, tool call with result and session id" do
    assistant = run_turn("Run date")
    assert_equal "ok", assistant.reload.status
    assert_includes assistant.content, "Polecenie `date`"
    call = assistant.tool_calls.sole
    assert_equal "Bash", call.name
    assert_equal "ok", call.status
    assert call.result.present?
    assert claude_session.session_id.present?
    assert_equal "claude_code", assistant.provider
  end

  # The id reported by the CLI is stored (the fixture reports the recorded session id).
  test "first turn starts session, second resumes it and sends only the new message" do
    run_turn("first")
    sid = claude_session.session_id
    run_turn("second")

    first, second = recorded
    assert_includes first["argv"], "--session-id"
    refute_includes first["argv"], "--resume"
    assert_equal sid, second["argv"][second["argv"].index("--resume") + 1]
    assert_equal "second", second["stdin"]
  end

  test "project permission mode and instructions reach the CLI" do
    @project.update!(permission_mode: "plan")
    run_turn("x")
    argv = recorded.first["argv"]
    assert_equal "plan", argv[argv.index("--permission-mode") + 1]
    assert_equal "Answer in English", argv[argv.index("--append-system-prompt") + 1]
  end

  test "denied tool is stored with status denied" do
    assistant = run_turn("curl", FAKE_TRANSCRIPT: @denied_turn)
    assert_equal "denied", assistant.tool_calls.sole.status
  end

  test "CLI failure marks message as error and does not store session" do
    assistant = run_turn("hi", FAKE_TRANSCRIPT: "", FAKE_EXIT: 3, FAKE_STDERR: "boom")
    assert_equal "error", assistant.reload.status
    assert_match(/CLI error: exit 3: boom/, assistant.content)
    assert_nil claude_session
  end

  # SPEC 005: a message sent while the model answers goes to the chat right away and to the model in the next turn.
  test "message sent while the model answers is queued and starts the next turn" do
    _u1, a1 = ConversationTurn.start(@conversation, "first")
    queued, none = ConversationTurn.start(@conversation, "second")
    queued2, = ConversationTurn.start(@conversation, "third")
    assert_nil none
    assert queued.queued?

    assert_enqueued_with(job: ConversationTurnJob) do
      with_fake_env(FAKE_TRANSCRIPT: @tool_turn, FAKE_RECORD: @record.path) do
        ConversationTurn.new(a1).run
      end
    end
    assert_equal "ok", queued.reload.status
    assert_equal "ok", queued2.reload.status
    a2 = @conversation.messages.where(role: "assistant").last
    assert a2.pending?
    assert_operator a2.id, :>, queued2.id

    with_fake_env(FAKE_TRANSCRIPT: @tool_turn, FAKE_RECORD: @record.path) do
      ConversationTurn.new(a2).run
    end
    first, second = recorded
    assert_equal "first", first["stdin"]
    assert_equal "second\n\nthird", second["stdin"]
  end

  test "first message sets the conversation title" do
    ConversationTurn.start(@conversation, "  How   does Propshaft work?  ")
    assert_equal "How does Propshaft work?", @conversation.reload.title
  end

  test "empty message is rejected" do
    assert_raises(ConversationTurn::Invalid) { ConversationTurn.start(@conversation, "   ") }
  end

  # SPEC 004 S3: Stop during an answer ends the CLI process and keeps the text so far.
  test "cancel during a running turn stops the CLI and keeps partial text" do
    _user, assistant = ConversationTurn.start(@conversation, "long")
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    worker = Thread.new do
      with_fake_env(FAKE_TRANSCRIPT: @tool_turn, FAKE_TAIL_DELAY: 30) do
        ConversationTurn.new(assistant).run
      end
    end

    50.times { break if ConversationTurn.running_pid(assistant.id); sleep 0.1 }
    assert ConversationTurn.running_pid(assistant.id), "the CLI did not start"
    sleep 0.5 # let some text arrive
    ConversationTurn.cancel(assistant.id)
    assert worker.join(10), "the turn did not finish after Stop"
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assistant.reload
    assert_equal "ok", assistant.status
    assert assistant.content.end_with?(ConversationTurn::STOPPED_NOTE)
    assert_includes assistant.content, "Polecenie `date`"
    assert_operator elapsed, :<, 10
    assert_nil ConversationTurn.running_pid(assistant.id)
  end

  # SPEC 004 S4: Stop before the job started - the CLI is never spawned.
  test "cancel before the job starts finishes without spawning the CLI" do
    _user, assistant = ConversationTurn.start(@conversation, "hi")
    ConversationTurn.cancel(assistant.id)
    with_fake_env(FAKE_TRANSCRIPT: @tool_turn, FAKE_RECORD: @record.path) do
      ConversationTurn.new(assistant).run
    end
    assert_equal ConversationTurn::STOPPED_NOTE, assistant.reload.content
    assert_equal "ok", assistant.status
    assert_empty File.read(@record.path)
  end

  # SPEC 002 S1: text shows up in the UI before the CLI process finishes.
  test "partial text is broadcast before the CLI process finishes" do
    seen = []
    recorder = Object.new
    recorder.define_singleton_method(:broadcast_replace_to) do |*_args, **kw|
      msg = kw.dig(:locals, :message)
      seen << [Process.clock_gettime(Process::CLOCK_MONOTONIC), msg&.content.to_s.dup] if msg
    end

    with_fake_env(FAKE_TRANSCRIPT: @tool_turn, FAKE_TAIL_DELAY: 1.0) do
      ConversationTurn.call(@conversation, "x", broadcaster: recorder)
    end
    finished_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    first_text_at = seen.find { |_t, content| content.present? }&.first
    assert first_text_at, "no broadcast with text"
    assert_operator finished_at - first_text_at, :>=, 0.8, "first text arrived only after the CLI finished"
  end
end
