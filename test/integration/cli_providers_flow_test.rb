require "test_helper"

# SPEC 013 G1/G2/G6: the CLIs page, per-project prompts, the header marker.
class CliProvidersFlowTest < ActionDispatch::IntegrationTest
  setup do
    @claude = fake_provider!
    @project = Project.create!(group: Group.create!(name: "G"), name: "P", working_dir: Rails.root.to_s)
  end

  test "the CLIs page saves a system prompt and the default model" do
    get cli_providers_path
    assert_response :success
    assert_select "#cli-claude_code textarea[name='cli_provider[system_prompt]']"
    assert_select "#cli-claude_code", /found/

    patch cli_provider_path(@claude), params: { cli_provider: { system_prompt: "Answer in Polish.", default_model: " opus " } }
    assert_redirected_to cli_providers_path(anchor: "cli-claude_code")
    assert_equal ["Answer in Polish.", "opus"], @claude.reload.values_at(:system_prompt, :default_model)

    patch cli_provider_path(@claude), params: { cli_provider: { system_prompt: "x" * (Instructions::MAX_LENGTH + 1) } }
    assert_response :unprocessable_entity
    assert_equal "Answer in Polish.", @claude.reload.system_prompt
  end

# Owner report: after saving, the old prompt showed until a reload (stale Turbo copy of the page).
test "saving from the page replaces the card with the saved prompt; the page is never cached" do
  get cli_providers_path
  assert_select "meta[name=turbo-cache-control][content=no-cache]"
  patch cli_provider_path(@claude), params: { cli_provider: { system_prompt: "New prompt." } },
                                    headers: { "Accept" => "text/vnd.turbo-stream.html" }
  assert_response :success
  assert_match %(action="replace" target="cli-claude_code"), response.body
  assert_match "New prompt.", response.body
  assert_match "Saved.", response.body
end

  test "per-CLI project prompts are saved from the project form" do
    get edit_project_path(@project)
    assert_select "textarea[name='project[cli_prompts][claude_code]']"
    patch project_path(@project), params: { project: { cli_prompts: { claude_code: "Use RSpec.", opencode: "" } } }
    assert_equal({ "claude_code" => "Use RSpec." }, @project.reload.cli_prompts)
  end

  test "the conversation header marks a custom prompt" do
    conversation = Conversation.create!(project: @project, mode: "single", provider_key: "claude_code")
    get conversation_path(conversation)
    assert_select ".chat-head .custom-prompt", 0
    @claude.update!(system_prompt: "Answer in Polish.")
    get conversation_path(conversation)
    assert_select ".chat-head a.custom-prompt[title=?]", "Answer in Polish."
  end
end
