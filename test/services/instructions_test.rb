require "test_helper"

# SPEC 013: the combined system prompt and its delivery to CLIs without a resume flag.
class InstructionsTest < ActiveSupport::TestCase
  ResumeFlag = Struct.new(:x) { def self.system_prompt_on_resume? = true }
  NoResumeFlag = Struct.new(:x) { def self.system_prompt_on_resume? = false }

  setup do
    @project = Project.create!(group: Group.create!(name: "G"), name: "P", working_dir: Rails.root.to_s,
                               shared_instructions: "Shared.")
    CliProvider.create!(key: "codex", name: "Codex", command: "codex", system_prompt: "Codex global.")
    CliProvider.create!(key: "claude_code", name: "Claude Code", command: "claude")
  end

  test "parts in order, empty ones skipped, channel rules last" do
    @project.update!(cli_prompts: { "codex" => "Codex here.", "claude_code" => "  " })
    assert_equal "Codex global.\n\nShared.\n\nCodex here.\n\nRULES", Instructions.build(@project, "codex", rules: "RULES")
    assert_equal "Shared.", Instructions.build(@project, "claude_code")
    assert_equal({ "codex" => "Codex here." }, @project.reload.cli_prompts)
    assert_equal "Shared.\n\nRULES", Instructions.build(@project, "codex", rules: "RULES", cli: false)
    assert Instructions.custom?(@project, "codex")
    refute Instructions.custom?(@project, "claude_code")
  end

  test "a resumed session without a resume flag gets changed instructions once" do
    session = CliSession.new(provider_key: "codex")
    legacy = "Shared."
    first = Instructions.deliver(NoResumeFlag, session, combined: "A", legacy: legacy, prompt: "hi", resume: true)
    assert_equal "#{Instructions::UPDATED_HEADER}\nA\n\n---\n\nhi", first
    assert_equal "hi", Instructions.deliver(NoResumeFlag, session, combined: "A", legacy: legacy, prompt: "hi", resume: true)
    removed = Instructions.deliver(NoResumeFlag, session, combined: nil, legacy: legacy, prompt: "hi", resume: true)
    assert_includes removed, Instructions::REMOVED_NOTE
  end

  test "no update for new sessions, CLIs with a resume flag, or old sessions that already had it" do
    assert_equal "hi", Instructions.deliver(NoResumeFlag, CliSession.new, combined: "A", legacy: "x", prompt: "hi", resume: false)
    assert_equal "hi", Instructions.deliver(ResumeFlag, CliSession.new, combined: "A", legacy: "x", prompt: "hi", resume: true)
    # Session from before SPEC 013 (no digest) whose instructions did not change.
    assert_equal "hi", Instructions.deliver(NoResumeFlag, CliSession.new, combined: "Shared.", legacy: "Shared.",
                                                                          prompt: "hi", resume: true)
  end

  test "prompts over the limit are refused" do
    long = "x" * (Instructions::MAX_LENGTH + 1)
    refute CliProvider.find_by(key: "codex").update(system_prompt: long)
    refute @project.update(cli_prompts: { "codex" => long })
    refute @project.update(shared_instructions: long)
  end
end
