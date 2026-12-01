require "test_helper"

# SPEC 015: inviting other CLIs turns a single-model conversation into a channel.
class InviteFlowTest < ActionDispatch::IntegrationTest
  setup do
    Discussion::Race.reset!
    fake_provider!
    fake_opencode_provider!
    @project = Project.create!(group: Group.create!(name: "G"), name: "p", working_dir: Rails.root.to_s)
    @conv = Conversation.create!(project: @project, mode: "single", provider_key: "claude_code", model: "opus")
    @q = @conv.messages.create!(role: "user", content: "Plan the API", status: "ok")
    @a = @conv.messages.create!(role: "assistant", content: "Step one…", status: "ok", provider: "claude_code", model: "opus")
    @session = @conv.cli_sessions.create!(provider_key: "claude_code", session_id: "sess-1", last_seen_message_id: @a.id)
    @pin = Pin.pin!(@a, 0)
  end

  teardown { Discussion::Race.reset! }

  test "a single conversation shows the invite menu with the other CLIs" do
    get conversation_path(@conv)
    assert_select "details.invite input[name='provider_keys[]']", 1
    assert_select "details.invite input[value=opencode]"
    assert_select "details.invite input[value=claude_code]", 0
  end

  test "inviting keeps history, pins and the current session; newcomers read everything" do
    post invite_conversation_path(@conv), params: { provider_keys: ["opencode"] }
    assert_redirected_to @conv
    @conv.reload
    assert @conv.channel?
    assert_equal [%w[claude_code opus], ["opencode", "vendor/default"]],
                 @conv.participants.map { |p| [p.provider_key, p.model] }
    assert_equal "sess-1", @session.reload.session_id
    assert_equal @a.id, @session.last_seen_message_id
    assert_equal [@pin.id], @conv.pins.pluck(:id)
    assert_match(/OpenCode joined/, @conv.messages.where(role: "system").last.content)

    opencode = @conv.cli_sessions.find_or_initialize_by(provider_key: "opencode")
    prompt = Discussion::Prompt.for_participant(@conv, opencode, upto: @conv.messages.maximum(:id))
    assert_includes prompt, "Plan the API"
    assert_includes prompt, "Step one…"

    follow_redirect!
    assert_select "#participants-bar details.participant", 2
    assert_select "details.invite", 0
  end

  test "inviting is refused while an answer is pending and for unknown CLIs" do
    pending = @conv.messages.create!(role: "assistant", content: "", status: "pending")
    post invite_conversation_path(@conv), params: { provider_keys: ["opencode"] }
    assert_equal "Wait for the answer or press Stop.", flash[:alert]
    refute @conv.reload.channel?

    pending.update!(status: "ok", content: "done")
    post invite_conversation_path(@conv), params: { provider_keys: ["nope", "claude_code"] }
    assert_equal "Choose at least one other CLI.", flash[:alert]
    refute @conv.reload.channel?
    assert_empty @conv.participants
  end
end
