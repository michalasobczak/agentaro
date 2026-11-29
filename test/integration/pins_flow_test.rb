# encoding: utf-8
require "test_helper"

# SPEC 011: pin buttons in the thread, the panel, pin / unpin / reorder.
class PinsFlowTest < ActionDispatch::IntegrationTest
  setup do
    project = Project.create!(group: Group.create!(name: "G"), name: "P", working_dir: Rails.root.to_s)
    @conversation = Conversation.create!(project: project, mode: "single", provider_key: "claude_code")
    @mine = @conversation.messages.create!(role: "user", content: "**not bold**\n\nsecond")
    @answer = @conversation.messages.create!(role: "assistant", provider: "claude_code",
                                             content: "Para one.\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n```\ncode\n```")
  end

  test "finished messages render as blocks with pin buttons; streaming ones do not" do
    @conversation.messages.create!(role: "assistant", content: "streaming", status: "pending")
    get conversation_path(@conversation)
    assert_select "#message_#{@answer.id} .msg-block", 3
    assert_select "#message_#{@answer.id} .msg-block[data-block-index='1'] table"
    assert_select "#message_#{@mine.id} .msg-block", 2
    assert_select "#message_#{@mine.id} .content .msg-block", "**not bold**📌"
    assert_select ".msg.pending .msg-block", 0
    assert_select "#pins-panel.empty"
    assert_select "#pins-count[hidden]"
    assert_select ".chat-columns .chat-resizer[data-action*='pins#startResize']"
  end

  test "pin, show in panel (text and table), unpin" do
    post conversation_pins_path(@conversation), params: { message_id: @answer.id, block_index: 1 },
                                                headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_match %(target="pins-panel"), response.body
    pin = @conversation.pins.sole

    get conversation_path(@conversation)
    assert_select "#pins-panel:not(.empty)"
    assert_select "#pins-panel .pins-list .pin .pin-content table"
    assert_select "#pins-panel .pins-table tbody tr", 1
    assert_select "#pins-panel a[data-message-id='#{@answer.id}'][data-block-index='1']", minimum: 1
    assert_select "#message_#{@answer.id} .msg-block.pinned[data-pin-id='#{pin.id}']"
    assert_select "#pins-count:not([hidden])", "📌 1"
    assert_equal({ "#{@answer.id}:1" => pin.id }, JSON.parse(css_select("#pins-panel").first["data-pinned"]))

    delete conversation_pin_path(@conversation, pin), headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_equal 0, @conversation.pins.count
  end

  test "pins render sanitized; reorder saves the order; pins stay in their conversation" do
    evil = @conversation.messages.create!(role: "assistant", content: "<script>alert(1)</script> hi")
    a = Pin.pin!(evil, 0)
    b = Pin.pin!(@mine, 0)
    patch reorder_conversation_pins_path(@conversation), params: { ids: [b.id, a.id] }
    assert_response :no_content
    assert_equal [b, a], @conversation.pins.ordered.to_a

    get conversation_path(@conversation)
    assert_no_match(/<script>alert/, css_select("#pins-panel").to_s)

    other = Conversation.create!(project: @conversation.project, mode: "single", provider_key: "claude_code")
    get conversation_path(other)
    assert_select "#pins-panel.empty"
    post conversation_pins_path(other), params: { message_id: @answer.id, block_index: 0 }
    assert_response :not_found
  end

  test "a pin of a removed message keeps its text" do
    Pin.pin!(@answer, 0)
    @answer.destroy
    get conversation_path(@conversation)
    assert_select "#pins-panel .pin", text: /message removed/
    assert_select "#pins-panel .pin-content", /Para one/
  end
end
