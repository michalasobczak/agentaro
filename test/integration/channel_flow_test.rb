require "test_helper"

# SPEC 009: creating a channel, posting, participants, Stop and Analyze from the UI.
class ChannelFlowTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    Discussion::Race.reset!
    fake_provider!
    fake_opencode_provider!
    @project = Project.create!(group: Group.create!(name: "G"), name: "p", working_dir: Rails.root.to_s)
  end

  teardown { Discussion::Race.reset! }

  test "'#' next to a project creates a channel with every enabled CLI" do
    get root_path
    assert_select "form[action='#{conversations_path}'] input[name=channel]"

    post conversations_path, params: { channel: 1, conversation: { project_id: @project.id } }
    channel = Conversation.last
    assert channel.channel?
    assert_redirected_to channel
    assert_equal %w[claude_code opencode], channel.participants.map(&:provider_key)
    assert_equal "vendor/default", channel.participants.last.model

    get conversation_path(channel)
    assert_select "#participants-bar details.participant", 2
    assert_select "form.analyze"
    assert_select "form.switcher", 0
  end

  test "posting in a channel stores the message and schedules a race; @mention is forced" do
    channel = Discussion.create_channel!(@project)
    assert_enqueued_with(job: DiscussionRaceJob, args: ->(a) { a[0] == channel.id && a[2] == ["opencode"] }) do
      post conversation_messages_path(channel), params: { content: "@opencode hi" }, as: :turbo_stream
    end
    assert_response :success
    assert_equal "@opencode hi", channel.messages.last.content
    assert channel.reload.busy?
    post stop_conversation_path(channel)
    refute channel.reload.busy?
  end

  test "participants can be removed, added and get a model" do
    channel = Discussion.create_channel!(@project)
    opencode = channel.participants.find_by(provider_key: "opencode")
    patch conversation_participant_path(channel, opencode), params: { participant: { model: "vendor/other" } }
    assert_equal "vendor/other", opencode.reload.model

    delete conversation_participant_path(channel, opencode)
    assert_equal %w[claude_code], channel.participants.reload.map(&:provider_key)
    post conversation_participants_path(channel), params: { provider_key: "opencode" }
    assert_equal %w[claude_code opencode], channel.participants.reload.map(&:provider_key)
  end

  # SPEC 010 G4/G6
  test "the channel composer carries the command menu; unknown commands are not sent" do
    channel = Discussion.create_channel!(@project)
    get conversation_path(channel)
    assert_select "form[data-controller~=command-menu] .command-menu[hidden]"
    menu = css_select("form[data-controller~=command-menu]").first["data-command-menu-commands-value"]
    assert_equal %w[/stop /conclude /vote], JSON.parse(menu).map { |c| c["label"] }

    assert_no_difference -> { channel.messages.count } do
      post conversation_messages_path(channel), params: { content: "/frobnicate" }, as: :turbo_stream
    end
    assert_includes response.body, "Unknown command /frobnicate"
  end

  test "Analyze creates a pending analysis message and enqueues it" do
    channel = Discussion.create_channel!(@project)
    assert_enqueued_with(job: DiscussionAnalysisJob) do
      post analyze_conversation_path(channel), params: { provider_key: "opencode" }
    end
    analysis = channel.messages.last
    assert analysis.analysis?
    assert_equal "opencode", analysis.provider
  end

  test "mute and unmute a participant from the participant bar" do
    channel = Discussion.create_channel!(@project)
    opencode = channel.participants.find_by(provider_key: "opencode")
    patch conversation_participant_path(channel, opencode), params: { muted: 1 }
    assert opencode.reload.muted?
    get conversation_path(channel)
    assert_select "details.participant.muted", 1
    patch conversation_participant_path(channel, opencode), params: { muted: 0 }
    refute opencode.reload.muted?
    assert_equal 1, opencode.hidden_ranges.size
  end
end
