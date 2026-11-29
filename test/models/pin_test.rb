# encoding: utf-8
require "test_helper"

class PinTest < ActiveSupport::TestCase
  setup do
    project = Project.create!(group: Group.create!(name: "G"), name: "P", working_dir: Rails.root.to_s)
    @conversation = Conversation.create!(project: project, mode: "single", provider_key: "claude_code")
    @answer = @conversation.messages.create!(role: "assistant", provider: "claude_code", content: "Intro.\n\n| a |\n|---|\n| 1 |")
  end

  test "pins a block as a snapshot with its source, once" do
    pin = Pin.pin!(@answer, 1)
    assert_equal "| a |\n|---|\n| 1 |", pin.content
    assert_equal "markdown", pin.format
    assert_equal "##{@answer.id} · #{@answer.author_label}", pin.source
    assert_equal pin, Pin.pin!(@answer, 1)
    assert_equal 1, @conversation.pins.count
  end

  test "owner messages are plain text; positions follow pinning order" do
    mine = @conversation.messages.create!(role: "user", content: "one\n\ntwo")
    first = Pin.pin!(mine, 1)
    second = Pin.pin!(@answer, 0)
    assert_equal "text", first.format
    assert_equal [first, second], @conversation.pins.ordered.to_a
    Pin.reorder!(@conversation, [second.id, first.id])
    assert_equal [second, first], @conversation.pins.ordered.to_a
  end

  test "streaming messages, commands and unknown blocks cannot be pinned" do
    pending = @conversation.messages.create!(role: "assistant", content: "partial", status: "pending")
    assert_raises(Pin::Invalid) { Pin.pin!(pending, 0) }
    assert_raises(Pin::Invalid) { Pin.pin!(@answer, 5) }
    assert_raises(Pin::Invalid) { Pin.pin!(@answer, -1) }
  end

  test "the snapshot outlives the message; the conversation takes its pins along" do
    pin = Pin.pin!(@answer, 0)
    @answer.destroy
    assert_nil pin.reload.message_id
    assert_equal "Intro.", pin.content
    @conversation.destroy
    assert_equal 0, Pin.count
  end

  test "excerpt drops markdown markers" do
    pin = Pin.new(content: "## Decision\n\n- use **SQLite** | fast")
    assert_equal "Decision use SQLite fast", pin.excerpt
  end
end
