require "test_helper"

# SPEC 009 Unit/Integration gates: the race for the floor with scripted fake CLIs.
class DiscussionRaceTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  class NullBroadcaster
    def method_missing(name, *) = name.to_s.start_with?("broadcast") ? nil : super
    def respond_to_missing?(name, priv = false) = name.to_s.start_with?("broadcast") || super
  end

  setup do
    Discussion::Race.reset!
    @dir = Dir.mktmpdir("race")
    @project = Project.create!(group: Group.create!(name: "G"), name: "p", working_dir: Rails.root.to_s)
    @b = NullBroadcaster.new
  end

  teardown do
    Discussion::Race.reset!
    FileUtils.rm_rf(@dir)
  end

  # --- helpers: transcripts in each CLI's own format, providers backed by wrapper scripts ---

  def claude_lines(text)
    deltas = text.scan(/.{1,3}/m).map do |chunk|
      { type: "stream_event", event: { type: "content_block_delta", delta: { type: "text_delta", text: chunk } } }
    end
    [{ type: "system", subtype: "init", session_id: "claude-sess" }, *deltas,
     { type: "assistant", message: { content: [{ type: "text", text: text }] } },
     { type: "result", subtype: "success", is_error: false, result: text }]
  end

  def codex_lines(text)
    [{ type: "thread.started", thread_id: "codex-thread" }, { type: "turn.started" },
     { type: "item.completed", item: { id: "item_0", type: "agent_message", text: text } },
     { type: "turn.completed", usage: {} }]
  end

  def opencode_lines(text)
    [{ type: "text", sessionID: "ses_open", part: { text: text } }]
  end

  LINES = { "claude_code" => :claude_lines, "codex" => :codex_lines, "opencode" => :opencode_lines }.freeze
  NAMES = { "claude_code" => "Claude Code", "codex" => "Codex", "opencode" => "OpenCode" }.freeze

  # says: what the participant answers; delay: seconds before its first output.
  # wrapped: the fake CLI runs as a child of the script (like the Codex launcher), not via exec.
  def provider!(key, says:, delay: 0, tail: 0, wrapped: false)
    transcript = File.join(@dir, "#{key}.jsonl")
    File.write(transcript, send(LINES.fetch(key), says).map(&:to_json).join("\n") + "\n")
    script = File.join(@dir, key)
    File.write(script, <<~SH)
      #!/bin/sh
      export FAKE_TRANSCRIPT="#{transcript}" FAKE_FIRST_DELAY="#{delay}" FAKE_TAIL_DELAY="#{tail}" FAKE_RECORD="#{record(key)}"
      #{wrapped ? '' : 'exec '}"#{RbConfig.ruby}" "#{FakeCli::FAKE}" "$@"
    SH
    File.chmod(0o755, script)
    provider = CliProvider.find_or_initialize_by(key: key)
    provider.update!(name: NAMES.fetch(key), command: script, enabled: true)
  end

  def record(key) = File.join(@dir, "#{key}.rec")
  def calls(key) = File.exist?(record(key)) ? File.readlines(record(key)).map { |l| JSON.parse(l) } : []

  def channel!
    Discussion.create_channel!(@project)
  end

  def owner_says(channel, text)
    channel.messages.create!(role: "user", content: text)
  end

  def run_race(channel, forced: [])
    Discussion::Race.new(channel, forced: forced, broadcaster: @b).run
  end

  def statements(channel) = Discussion::Race.statements(channel).order(:id).to_a

  # --- tests ---

  test "the first participant to start speaking takes the floor; the others are stopped" do
    provider!("claude_code", says: "Late thought that must never appear.", delay: 20, wrapped: true)
    provider!("codex", says: "I think the cache is the bottleneck.", delay: 0)
    provider!("opencode", says: "PASS", delay: 0.3)
    channel = channel!
    owner_says(channel, "Why is the build slow?")

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    assert_enqueued_with(job: DiscussionRaceJob) { run_race(channel) }
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    spoken = statements(channel)
    assert_equal 1, spoken.size
    assert_equal "codex", spoken.first.provider
    assert_equal "I think the cache is the bottleneck.", spoken.first.content
    assert_equal "ok", spoken.first.status
    assert_operator elapsed, :<, 10, "the slow participant was not stopped"
    assert_equal "codex-thread", channel.cli_sessions.find_by(provider_key: "codex").session_id
    assert_equal spoken.first.id, channel.cli_sessions.find_by(provider_key: "codex").last_seen_message_id
  end

  test "when everyone passes the channel goes quiet" do
    provider!("claude_code", says: "PASS")
    provider!("codex", says: "PASS.")
    provider!("opencode", says: "pass")
    channel = channel!
    owner_says(channel, "Anything to add?")

    assert_no_enqueued_jobs(only: DiscussionRaceJob) { run_race(channel) }
    assert_empty statements(channel)
    assert_equal %w[passed passed passed], channel.participants.reload.map(&:state)
    # Passing still means the participant has read the thread.
    assert channel.cli_sessions.find_by(provider_key: "claude_code").last_seen_message_id.present?
  end

  test "PASS split over token deltas is recognised" do
    provider!("claude_code", says: "PASS") # deltas "PAS", "S"
    channel = channel!
    channel.participants.where.not(provider_key: "claude_code").destroy_all
    owner_says(channel, "?")
    run_race(channel)
    assert_empty statements(channel)
  end

  test "participants receive the thread labelled by author and number, and the discussion rules" do
    provider!("claude_code", says: "PASS")
    channel = channel!
    channel.participants.where.not(provider_key: "claude_code").destroy_all
    question = owner_says(channel, "What is Propshaft?")
    run_race(channel)

    call = calls("claude_code").last
    assert_includes call["stdin"], "[##{question.id} Owner]\nWhat is Propshaft?"
    assert_includes call["stdin"], "answer exactly PASS"
    system_prompt = call["argv"][call["argv"].index("--append-system-prompt") + 1]
    assert_includes system_prompt, "group discussion"
  end

  test "a participant who spoke twice in a row sits out the next race" do
    provider!("claude_code", says: "PASS")
    provider!("codex", says: "Third in a row?")
    channel = channel!
    channel.participants.find_by(provider_key: "opencode")&.destroy
    owner_says(channel, "Go")
    2.times { channel.messages.create!(role: "assistant", provider: "codex", content: "point") }

    run_race(channel)
    assert_empty calls("codex"), "codex should not have been asked"
    assert_equal 1, calls("claude_code").size
  end

  test "the statement limit pauses the channel with a note" do
    provider!("claude_code", says: "More!")
    channel = channel!
    owner_says(channel, "Go")
    Discussion::Race::MAX_STATEMENTS.times { |i| channel.messages.create!(role: "assistant", provider: %w[codex opencode][i % 2], content: "x") }

    assert_no_enqueued_jobs(only: DiscussionRaceJob) { run_race(channel) }
    assert_empty calls("claude_code")
    assert_equal Discussion::Race::LIMIT_NOTE, channel.messages.last.content
  end

  test "@mentions give the floor without a race, in order" do
    provider!("claude_code", says: "Claude here.")
    provider!("codex", says: "Codex here.")
    provider!("opencode", says: "OpenCode here.")
    channel = channel!
    assert_equal %w[codex claude_code], Discussion.mentions(channel, "@codex and then @claude, what do you think? mail@x.org")

    owner_says(channel, "@codex go")
    assert_enqueued_with(job: DiscussionRaceJob) { run_race(channel, forced: ["codex"]) }
    assert_equal ["codex"], statements(channel).map(&:provider)
    assert_empty calls("claude_code")
    assert_empty calls("opencode")
  end

  test "the owner's message interrupts a statement and starts a new race" do
    provider!("codex", says: "A long statement that is still being written", tail: 30)
    channel = channel!
    channel.participants.where.not(provider_key: "codex").destroy_all
    owner_says(channel, "Talk")

    worker = Thread.new { run_race(channel) }
    50.times { break if statements(channel).any? || channel.messages.pending.exists?; sleep 0.1 }
    assert channel.messages.pending.exists?, "the statement did not start"

    assert_enqueued_with(job: DiscussionRaceJob) { Discussion.post!(channel, "Wait, different question", broadcaster: @b) }
    assert worker.join(10), "the race did not end after the interruption"

    interrupted = statements(channel).first
    assert interrupted.content.end_with?(Discussion::Race::INTERRUPTED_NOTE)
    assert_includes interrupted.content, "A long statement"
    assert_equal "Wait, different question", channel.messages.where(role: "user").last.content
  end

  test "a stale scheduled race does nothing after Stop" do
    provider!("codex", says: "Hello")
    channel = channel!
    owner_says(channel, "Hi")
    gen = Discussion::Race.start_later(channel, broadcaster: @b)
    Discussion::Race.stop(channel.id)
    Discussion::Race.run_scheduled(channel.id, gen, [], broadcaster: @b)
    assert_empty calls("codex")
    refute Discussion::Race.running?(channel.id)
  end

  test "a participant whose draft was not posted is told so next time" do
    provider!("codex", says: "x")
    channel = channel!
    session = channel.cli_sessions.create!(provider_key: "codex", session_id: "t", last_seen_message_id: 0, draft_discarded: true)
    owner_says(channel, "Next")
    prompt = Discussion::Prompt.for_participant(channel, session, upto: channel.messages.maximum(:id))
    assert prompt.start_with?(Discussion::Prompt::DRAFT_NOTE)
  end

  test "cross-analysis is stored as an analysis message and never sent to participants" do
    provider!("claude_code", says: "**Agreement**: caching (#1).")
    channel = channel!
    owner_says(channel, "Topic")
    message = Discussion::Analysis.start(channel, "claude_code")
    Discussion::Analysis.new(message, broadcaster: @b).run

    assert message.reload.analysis?
    assert_equal "ok", message.status
    assert_includes message.content, "Agreement"
    assert_includes calls("claude_code").last["stdin"], "Contradictions"
    refute_includes Discussion::Prompt.readable(channel).pluck(:id), message.id
  end
end
