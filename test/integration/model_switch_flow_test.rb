require "test_helper"

# SPEC 006: switching the CLI/model from the conversation header (Integration gate).
class ModelSwitchFlowTest < ActionDispatch::IntegrationTest
  setup do
    fake_provider!
    @opencode = fake_opencode_provider!(default_model: "opencode-go/deepseek-v4.1-flash")
    @project = Project.create!(group: Group.create!(name: "G"), name: "P", working_dir: Rails.root.to_s)
    @conversation = Conversation.create!(project: @project, mode: "single", provider_key: "claude_code")
  end

  test "switching the CLI uses its default model and leaves a note when there are messages" do
    @conversation.messages.create!(role: "user", content: "hi")
    patch conversation_path(@conversation), params: { conversation: { provider_key: "opencode" } }
    @conversation.reload
    assert_equal "opencode", @conversation.provider_key
    assert_equal "opencode-go/deepseek-v4.1-flash", @conversation.effective_model
    assert_equal "Switched to OpenCode · opencode-go/deepseek-v4.1-flash", @conversation.messages.last.content
    assert_equal "system", @conversation.messages.last.role
  end

  test "choosing a model remembers it as the CLI default; no note in an empty conversation" do
    patch conversation_path(@conversation), params: { conversation: { provider_key: "opencode", model: "opencode/other" } }
    assert_equal "opencode/other", @conversation.reload.model
    assert_equal "opencode/other", @opencode.reload.default_model
    assert_equal 0, @conversation.messages.count
  end

  test "unchanged switcher submit does nothing" do
    @conversation.messages.create!(role: "user", content: "hi")
    patch conversation_path(@conversation), params: { conversation: { provider_key: "claude_code", model: "" } }
    assert_equal 1, @conversation.messages.count
  end

  test "unknown CLI is rejected" do
    patch conversation_path(@conversation), params: { conversation: { provider_key: "nope" } }, headers: { "Referer" => conversation_url(@conversation) }
    follow_redirect!
    assert_select ".flash.alert", /Unknown or disabled CLI/
    assert_equal "claude_code", @conversation.reload.provider_key
  end

  test "header shows the switcher and answers show their author" do
    @conversation.messages.create!(role: "assistant", content: "x", provider: "opencode", model: "opencode/m")
    get conversation_path(@conversation)
    assert_select ".switcher select[name='conversation[provider_key]'] option", 2
    assert_select ".msg.assistant .role", "OpenCode · opencode/m"
  end

  test "models endpoint returns default and suggestions" do
    get provider_models_path(key: "claude_code")
    assert_response :success
    assert_includes response.parsed_body["models"], "opus"
  end

  test "plus button reuses the CLI and model of the latest conversation in the project" do
    @conversation.update!(provider_key: "opencode", model: "opencode/m")
    post conversations_path, params: { conversation: { project_id: @project.id } }
    created = Conversation.order(:id).last
    assert_equal ["opencode", "opencode/m"], [created.provider_key, created.model]
  end
end
