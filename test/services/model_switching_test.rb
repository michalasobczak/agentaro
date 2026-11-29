require "test_helper"

# SPEC 006: one CLI session per (conversation, CLI) and catch-up of missed messages.
class ModelSwitchingTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    fake_provider!
    fake_opencode_provider!(default_model: "opencode-go/deepseek-v4.1-flash")
    project = Project.create!(group: Group.create!(name: "G"), name: "p", working_dir: Rails.root.to_s)
    @conversation = Conversation.create!(project: project, mode: "single", provider_key: "claude_code")
    @record = Tempfile.new("rec")
  end

  teardown { @record.close! }

  def turn(text, transcript)
    with_fake_env(FAKE_TRANSCRIPT: file_fixture(transcript).to_s, FAKE_RECORD: @record.path) do
      ConversationTurn.call(@conversation, text)
    end
  end

  def calls = File.readlines(@record.path).map { |l| JSON.parse(l) }
  def switch(key, model = nil) = @conversation.update!(provider_key: key, model: model)

  test "Claude -> OpenCode -> Claude: catch-up and per-CLI sessions (S2)" do
    claude_answer = turn("first question", "claude_tool_turn.jsonl")
    claude_sid = @conversation.cli_sessions.find_by!(provider_key: "claude_code").session_id

    switch("opencode")
    oc_answer = turn("second question", "opencode_tool_turn.jsonl")
    oc_call = calls.last
    # OpenCode is new to the conversation: the earlier exchange comes first, labelled by author.
    assert_match(/\AConversation so far that you have not seen/, oc_call["stdin"])
    assert_includes oc_call["stdin"], "[You]\nfirst question"
    assert_includes oc_call["stdin"], "[Claude Code]\n#{claude_answer.reload.content}"
    assert oc_call["stdin"].end_with?("New message from the user:\n\nsecond question")
    assert_equal "opencode-go/deepseek-v4.1-flash", oc_call["argv"][oc_call["argv"].index("-m") + 1]
    refute_includes oc_call["argv"], "-s"
    assert_equal "opencode", oc_answer.reload.provider
    assert_equal "opencode-go/deepseek-v4.1-flash", oc_answer.model
    oc_session = @conversation.cli_sessions.find_by!(provider_key: "opencode")
    assert_match(/\Ases_/, oc_session.session_id)

    switch("claude_code")
    turn("third question", "claude_tool_turn.jsonl")
    back = calls.last
    # Claude resumes its own session and gets only what it missed.
    assert_equal claude_sid, back["argv"][back["argv"].index("--resume") + 1]
    refute_includes back["stdin"], "first question"
    assert_includes back["stdin"], "[You]\nsecond question"
    assert_includes back["stdin"], "[OpenCode · opencode-go/deepseek-v4.1-flash]\n#{oc_answer.content}"
    assert back["stdin"].end_with?("third question")
  end

  test "staying on one CLI sends no catch-up" do
    turn("one", "claude_tool_turn.jsonl")
    turn("two", "claude_tool_turn.jsonl")
    assert_equal "two", calls.last["stdin"]
  end

  test "resuming OpenCode passes its reported session id with -s" do
    switch("opencode")
    turn("one", "opencode_tool_turn.jsonl")
    sid = @conversation.cli_sessions.find_by!(provider_key: "opencode").session_id
    turn("two", "opencode_resume_turn.jsonl")
    assert_equal sid, calls.last["argv"][calls.last["argv"].index("-s") + 1]
    assert_equal "two", calls.last["stdin"]
  end

  test "system notes are never sent to a CLI" do
    turn("one", "claude_tool_turn.jsonl")
    @conversation.messages.create!(role: "system", content: "Switched to OpenCode")
    switch("opencode")
    turn("two", "opencode_tool_turn.jsonl")
    refute_includes calls.last["stdin"], "Switched to"
  end
end
