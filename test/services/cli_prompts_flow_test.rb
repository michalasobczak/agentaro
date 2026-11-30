require "test_helper"
require_relative "../support/channel_test_helpers"

# SPEC 013 G4/G5: every run gets its CLI's combined prompt; Codex gets changes once on resume.
class CliPromptsFlowTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ChannelTestHelpers

  def single(key)
    Conversation.create!(project: @project, mode: "single", provider_key: key)
  end

  def turn(conversation, text)
    _user, assistant = ConversationTurn.start(conversation, text)
    ConversationTurn.new(assistant, broadcaster: @b).run
  end

  test "Codex: prompt on the first message, an update once after a change, nothing when unchanged" do
    provider!("codex", says: "ok")
    CliProvider.find_by(key: "codex").update!(system_prompt: "End with ZEBRA.")
    conversation = single("codex")

    turn(conversation, "one")
    assert_includes calls("codex")[0]["stdin"], "End with ZEBRA."

    @project.update!(cli_prompts: { "codex" => "Be brief." })
    turn(conversation, "two")
    second = calls("codex")[1]["stdin"]
    assert second.start_with?(Instructions::UPDATED_HEADER), second
    assert_includes second, "End with ZEBRA.\n\nBe brief."
    assert_includes calls("codex")[1]["argv"], "resume"

    turn(conversation, "three")
    refute_includes calls("codex")[2]["stdin"], Instructions::UPDATED_HEADER
  end

  test "Claude Code gets its own prompt as a flag; another CLI's prompt never reaches it" do
    provider!("claude_code", says: "ok")
    provider!("codex", says: "ok")
    CliProvider.find_by(key: "codex").update!(system_prompt: "CODEX ONLY")
    CliProvider.find_by(key: "claude_code").update!(system_prompt: "CLAUDE ONLY")
    turn(single("claude_code"), "hi")
    argv = calls("claude_code").last["argv"]
    prompt = argv[argv.index("--append-system-prompt") + 1]
    assert_equal "CLAUDE ONLY", prompt
    refute_includes argv.join(" "), "CODEX ONLY"
  end

  test "in a channel each participant gets its prompt followed by the channel rules" do
    provider!("claude_code", says: "PASS")
    provider!("codex", says: "PASS")
    CliProvider.find_by(key: "codex").update!(system_prompt: "CODEX ONLY")
    channel = channel!
    channel.participants.find_by(provider_key: "opencode")&.destroy
    owner_says(channel, "Thoughts?")
    run_race(channel)

    codex = calls("codex").last["stdin"]
    assert_operator codex.index("CODEX ONLY"), :<, codex.index("answer exactly PASS")
    claude = calls("claude_code").last["argv"]
    rules = claude[claude.index("--append-system-prompt") + 1]
    assert_includes rules, "answer exactly PASS"
    refute_includes rules, "CODEX ONLY"
  end
end
