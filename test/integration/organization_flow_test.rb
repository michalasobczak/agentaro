require "test_helper"

# SPEC 003: Integration gate (request).
class OrganizationFlowTest < ActionDispatch::IntegrationTest
  setup do
    fake_provider!
    @group = Group.create!(name: "Clients")
    @other = Group.create!(name: "Internal")
    @project = Project.create!(group: @group, name: "Shop", working_dir: Rails.root.to_s)
    @conversation = Conversation.create!(project: @project, mode: "single", provider_key: "claude_code", title: "Cart conversation")
  end

  def sidebar_text
    get root_path
    css_select("nav.tree").text
  end

  test "archiving hides from sidebar and shows in Archive; unarchive brings it back" do
    patch archive_conversation_path(@conversation)
    refute_includes sidebar_text, "Cart conversation"
    get archive_path
    assert_select "td", text: /Cart conversation/

    patch unarchive_conversation_path(@conversation)
    assert_includes sidebar_text, "Cart conversation"
  end

  test "archived group disappears with its content and comes back" do
    patch archive_group_path(@group)
    refute_includes sidebar_text, "Shop"
    get archive_path
    assert_select "td strong", text: "Clients"
    patch unarchive_group_path(@group)
    assert_includes sidebar_text, "Shop"
  end

  test "archived conversation cannot be continued" do
    @conversation.archive!
    get conversation_path(@conversation)
    assert_select ".archived-banner"
    assert_select "#composer", count: 0
    post conversation_messages_path(@conversation), params: { content: "hi" }, as: :turbo_stream
    assert_match(/archived/, response.body)
    assert_equal 0, @conversation.messages.count
  end

  test "deleting a conversation removes it and returns to root when it was open" do
    delete conversation_path(@conversation), headers: { "Referer" => conversation_url(@conversation) }
    assert_redirected_to root_url
    refute Conversation.exists?(@conversation.id)
  end

  test "deleting a project cascades to conversations and messages" do
    @conversation.messages.create!(role: "user", content: "x")
    delete project_path(@project)
    refute Project.exists?(@project.id)
    assert_equal 0, Message.count
  end

  test "conversation with a pending answer cannot be archived or deleted, nor its project or group" do
    @conversation.messages.create!(role: "assistant", content: "", status: "pending")
    patch archive_conversation_path(@conversation)
    delete conversation_path(@conversation)
    delete project_path(@project)
    delete group_path(@group)
    assert @conversation.reload.active?
    assert Project.exists?(@project.id)
    assert Group.exists?(@group.id)
    follow_redirect!
    assert_select ".flash.alert", /answering/
  end

  test "reorder endpoint saves group order and rejects unknown ids" do
    patch reorder_groups_path, params: { ids: [@other.id, @group.id] }
    assert_response :no_content
    assert_equal [@other, @group], Group.ordered.to_a

    patch reorder_groups_path, params: { ids: [@group.id, 999_999] }
    assert_response :unprocessable_entity
  end

  test "dragging a project into another group moves it with its conversations" do
    patch reorder_projects_path, params: { group_id: @other.id, ids: [@project.id] }
    assert_response :no_content
    assert_equal @other.id, @project.reload.group_id
    assert_equal @other.id, @conversation.reload.project.group_id

    patch reorder_projects_path, params: { group_id: 999_999, ids: [@project.id] }
    assert_response :unprocessable_entity
  end

  test "collapse state is stored and rendered after reload" do
    patch collapse_group_path(@other), params: { collapsed: "true" }
    assert_response :no_content
    assert @other.reload.collapsed
    get root_path
    assert_select "section.tree-group-block.collapsed[data-sortable-id=?]", @other.id.to_s
  end

  test "group of the open conversation is shown expanded even when collapsed" do
    @group.update!(collapsed: true)
    get conversation_path(@conversation)
    assert_select "section.tree-group-block.collapsed[data-sortable-id=?]", @group.id.to_s, count: 0
  end

  test "rename conversation; empty name falls back to automatic" do
    patch conversation_path(@conversation), params: { conversation: { title: "  New   name " } }
    assert_equal "New name", @conversation.reload.title
    patch conversation_path(@conversation), params: { conversation: { title: "" } }
    assert_nil @conversation.reload.title
  end

  test "project page lists all active conversations newest first" do
    10.times { |i| Conversation.create!(project: @project, mode: "single", provider_key: "claude_code", title: "R#{i}") }
    get project_path(@project)
    assert_select ".list li", 11
    get root_path
    assert_select ".tree-more", text: /show all \(11\)/
  end
end
