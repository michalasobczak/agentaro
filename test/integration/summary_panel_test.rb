# encoding: utf-8
require "test_helper"

# SPEC 016: the Summary tab of a channel's right panel.
class SummaryPanelTest < ActionDispatch::IntegrationTest
  setup do
    fake_provider!
    CliProvider.create!(key: "codex", name: "Codex", command: "codex", enabled: true)
    @project = Project.create!(group: Group.create!(name: "G"), name: "P", working_dir: Rails.root.to_s)
    @channel = Conversation.create!(project: @project, mode: "channel", provider_key: "claude_code")
    @channel.participants.create!(provider_key: "claude_code", position: 0)
    @channel.participants.create!(provider_key: "codex", position: 1)
    @ask = @channel.messages.create!(role: "user", content: "Which one?", summary: "Which one?")
    @codex = @channel.messages.create!(role: "assistant", provider: "codex", content: "I pick Codex. Because diffs.",
                                       summary: "Picks Codex for reviewable diffs.")
    @claude = @channel.messages.create!(role: "assistant", provider: "claude_code", content: "**Claude**, for long work. More.")
  end

  test "a channel shows the panel with Summary and Pinned tabs, even without pins" do
    get conversation_path(@channel)
    assert_select "#pins-panel.empty", 0
    assert_select "#pins-panel[data-channel='true']"
    assert_select ".panel-tabs [data-tab=summary]", "Summary (3)"
    assert_select ".panel-tabs [data-tab=pinned]", "Pinned (0)"
    assert_select ".summary-list .summary-item", 3
    assert_select ".summary-item.author-1 a[data-message-id='#{@codex.id}'][data-action='pins#jump']"
    assert_select ".summary-item.author-1 .summary-text", "Picks Codex for reviewable diffs."
    assert_select ".summary-item.unsummarized .summary-text", "Claude, for long work."
    assert_select ".summary-item .summary-author", "You"
    assert_select "#pins-count:not([hidden])"
  end

  test "a single-model conversation has no Summary tab" do
    single = Conversation.create!(project: @project, mode: "single", provider_key: "claude_code")
    single.messages.create!(role: "user", content: "hi")
    get conversation_path(single)
    assert_select "#pins-panel.empty"
    assert_select ".panel-tabs", 0
    assert_select ".summary-list", 0
  end
end
