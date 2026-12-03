# encoding: utf-8
require "test_helper"

# SPEC 016: the Summary tab of a channel's right panel (paragraphs).
class SummaryPanelTest < ActionDispatch::IntegrationTest
  setup do
    fake_provider!
    CliProvider.create!(key: "codex", name: "Codex", command: "codex", enabled: true)
    @project = Project.create!(group: Group.create!(name: "G"), name: "P", working_dir: Rails.root.to_s)
    @channel = Conversation.create!(project: @project, mode: "channel", provider_key: "claude_code")
    @channel.participants.create!(provider_key: "claude_code", position: 0)
    @channel.participants.create!(provider_key: "codex", position: 1)
    @ask = @channel.messages.create!(role: "user", content: "Which one?")
    @codex = @channel.messages.create!(role: "assistant", provider: "codex", content: "I pick Codex.")
  end

  test "a channel without paragraphs yet shows the panel and when the first one comes" do
    get conversation_path(@channel)
    assert_select "#pins-panel.empty", 0
    assert_select "#pins-panel[data-channel='true']"
    assert_select ".panel-tabs [data-tab=summary]", "Summary (0)"
    assert_select ".panel-tabs [data-tab=pinned]", "Pinned (0)"
    assert_select ".summary-waiting", /2 new messages — next paragraph at about \d\d:\d\d/
    assert_select "#pins-count:not([hidden])"
  end

  test "paragraphs render as Markdown with their time range and a jump to their start" do
    @channel.summary_paragraphs.create!(content: "**You** asked; **Codex** picks itself.",
                                        first_message_id: @ask.id, last_message_id: @codex.id)
    get conversation_path(@channel)
    assert_select ".panel-tabs [data-tab=summary]", "Summary (1)"
    assert_select ".summary-para", 1
    assert_select ".summary-para .summary-text strong", "Codex"
    assert_select ".summary-para a.summary-range[data-message-id='#{@ask.id}'][data-action='pins#jump']",
                  /\d\d:\d\d · ##{@ask.id}–##{@codex.id}/
    assert_select ".summary-waiting", 0
  end

  test "the newest paragraph comes first, below the note about waiting messages" do
    @channel.summary_paragraphs.create!(content: "First part.", first_message_id: @ask.id, last_message_id: @ask.id)
    @channel.summary_paragraphs.create!(content: "Second part.", first_message_id: @codex.id, last_message_id: @codex.id)
    later = @channel.messages.create!(role: "user", content: "And now?")
    get conversation_path(@channel)
    assert_equal ["Second part.", "First part."], css_select(".summary-para .summary-text").map { |n| n.text.strip }
    assert_select ".summary-list > :first-child.summary-waiting", /1 new message/
    assert later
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
