require "test_helper"

# Live "is thinking / is writing" labels under the thread.
class ActivityHelperTest < ActionView::TestCase
  include ActivityHelper

  setup do
    fake_provider!
    fake_opencode_provider!
    @project = Project.create!(group: Group.create!(name: "G"), name: "p", working_dir: Rails.root.to_s)
  end

  test "a channel shows every model that thinks or writes, nothing once they are done" do
    channel = Discussion.create_channel!(@project)
    claude, opencode = channel.participants.order(:position).to_a
    claude.update!(state: "thinking")
    opencode.update!(state: "speaking")
    assert_equal [[claude.name, "thinking"], [opencode.name, "writing"]],
                 activity_items(channel.reload).map { |i| [i[:name], i[:state]] }

    channel.participants.update_all(state: "idle")
    assert_empty activity_items(channel.reload)
  end

  test "a single conversation shows thinking, then writing from the streamed text" do
    conv = Conversation.create!(project: @project, mode: "single", provider_key: "claude_code")
    answer = conv.messages.create!(role: "assistant", content: "", status: "pending")
    assert_equal ["thinking"], activity_items(conv).map { |i| i[:state] }

    answer.content = "Hel"
    assert_equal ["writing"], activity_items(conv, live: answer).map { |i| i[:state] }

    answer.update!(status: "ok", content: "Hello")
    assert_empty activity_items(conv)
  end
end
