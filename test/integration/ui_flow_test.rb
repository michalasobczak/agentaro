require "test_helper"

class UiFlowTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup { fake_provider! }

  # SPEC 002 S4: grupa -> projekt -> rozmowa wylacznie przez UI.
  test "user creates group, project and conversation through the UI" do
    get root_path
    assert_select "a[href=?]", new_group_path

    post groups_path, params: { group: { name: "Klienci" } }
    group = Group.find_by!(name: "Klienci")
    assert_redirected_to new_project_path(group_id: group.id)

    post projects_path, params: { project: { group_id: group.id, name: "Agentaro",
                                             working_dir: Rails.root.to_s, permission_mode: "acceptEdits" } }
    project = Project.find_by!(name: "Agentaro")
    assert_redirected_to new_conversation_path(project_id: project.id)

    get new_conversation_path(project_id: project.id)
    assert_response :success

    assert_enqueued_with(job: ConversationTurnJob) do
      post conversations_path, params: { conversation: { project_id: project.id, provider_key: "claude_code" },
                                         first_message: "Cześć" }
    end
    conversation = Conversation.last
    follow_redirect!
    assert_response :success
    assert_select ".tree-project", text: /Agentaro/
    assert_select "##{ActionView::RecordIdentifier.dom_id(conversation.messages.last)}.pending"
    assert_select "#composer textarea[disabled]"
  end

  test "sending a message responds with turbo stream and enqueues the job" do
    project = Project.create!(group: Group.create!(name: "G"), name: "P", working_dir: Rails.root.to_s)
    conversation = Conversation.create!(project: project, mode: "single", provider_key: "claude_code")

    assert_enqueued_with(job: ConversationTurnJob) do
      post conversation_messages_path(conversation), params: { content: "hej" }, as: :turbo_stream
    end
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_match(/turbo-stream action="append" target="messages"/, response.body)

    post conversation_messages_path(conversation), params: { content: "znowu" }, as: :turbo_stream
    assert_match(/Model jeszcze odpowiada/, response.body)
  end

  test "invalid project shows errors" do
    group = Group.create!(name: "G")
    post projects_path, params: { project: { group_id: group.id, name: "X", working_dir: "/nie/ma/takiego",
                                             permission_mode: "acceptEdits" } }
    assert_response :unprocessable_entity
    assert_select ".errors", /nie istnieje/
  end

  test "deleting a group removes its projects" do
    group = Group.create!(name: "G")
    Project.create!(group: group, name: "P", working_dir: Rails.root.to_s)
    delete group_path(group)
    assert_redirected_to groups_path
    assert_equal 0, Project.count
  end
end
