require "test_helper"

# SPEC 007 Integration gate: a conversation switched to Codex runs its next turn on Codex,
# labels the answer and stores the Codex thread id for `resume`.
class CodexTurnTest < ActiveSupport::TestCase
  setup do
    fake_provider!
    CliProvider.create!(key: "codex", name: "Codex", command: FAKE, enabled: true)
    project = Project.create!(group: Group.create!(name: "G"), name: "p", working_dir: Rails.root.to_s)
    @conversation = Conversation.create!(project: project, mode: "single", provider_key: "codex", model: "gpt-6-luna")
    @record = Tempfile.new("rec")
  end

  teardown { @record.close! }

  def turn(text, fixture)
    with_fake_env(FAKE_TRANSCRIPT: file_fixture(fixture).to_s, FAKE_RECORD: @record.path) do
      ConversationTurn.call(@conversation, text, broadcaster: Class.new { def method_missing(*) = nil; def respond_to_missing?(*) = true }.new)
    end
  end

  test "Codex answers, shows the shell call, and the second turn resumes its thread" do
    first = turn("Run date", "codex_tool_turn.jsonl")
    assert_equal "ok", first.reload.status
    assert_equal "Codex · gpt-6-luna", CliProvider.label(first.provider, first.model)
    assert_equal "shell", first.tool_calls.sole.name
    session = @conversation.cli_sessions.find_by(provider_key: "codex")
    assert_equal "01a22812-b102-7cb0-8afc-237f4548b3c3", session.session_id

    turn("What word?", "codex_resume_turn.jsonl")
    argv = File.readlines(@record.path).map { |l| JSON.parse(l)["argv"] }.last
    assert_equal ["resume", "01a22812-b102-7cb0-8afc-237f4548b3c3", "-"], [argv[3], *argv.last(2)]
  end
end
