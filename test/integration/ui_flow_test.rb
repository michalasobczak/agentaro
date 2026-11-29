require "test_helper"

class UiFlowTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup { fake_provider! }

  # SPEC 002 S4: group -> project -> conversation through the UI only.
  test "user creates group, project and conversation through the UI" do
    get root_path
    assert_select "a[href=?]", new_group_path

    post groups_path, params: { group: { name: "Clients" } }
    group = Group.find_by!(name: "Clients")
    assert_redirected_to new_project_path(group_id: group.id)

    post projects_path, params: { project: { group_id: group.id, name: "Agentaro",
                                             working_dir: Rails.root.to_s, permission_mode: "acceptEdits" } }
    project = Project.find_by!(name: "Agentaro")
    assert_redirected_to new_conversation_path(project_id: project.id)

    get new_conversation_path(project_id: project.id)
    assert_response :success

    assert_enqueued_with(job: ConversationTurnJob) do
      post conversations_path, params: { conversation: { project_id: project.id, provider_key: "claude_code" },
                                         first_message: "Hello" }
    end
    conversation = Conversation.last
    follow_redirect!
    assert_response :success
    assert_select ".tree-project", text: /Agentaro/
    assert_select "##{ActionView::RecordIdentifier.dom_id(conversation.messages.last)}.pending"
    assert_select "#composer textarea:not([disabled])"
    assert_select "#turn-status button.stop"
  end

  test "plus button creates a conversation in one click and opens it" do
    project = Project.create!(group: Group.create!(name: "G"), name: "P", working_dir: Rails.root.to_s)
    assert_difference -> { Conversation.count }, 1 do
      post conversations_path, params: { conversation: { project_id: project.id } }
    end
    conversation = Conversation.last
    assert_equal "claude_code", conversation.provider_key
    assert_redirected_to conversation_path(conversation)

    post conversations_path, params: { from: conversation.id }
    assert_equal project.id, Conversation.last.project_id
  end

  test "sending a message responds with turbo stream and enqueues the job" do
    project = Project.create!(group: Group.create!(name: "G"), name: "P", working_dir: Rails.root.to_s)
    conversation = Conversation.create!(project: project, mode: "single", provider_key: "claude_code")

    assert_enqueued_with(job: ConversationTurnJob) do
      post conversation_messages_path(conversation), params: { content: "hi" }, as: :turbo_stream
    end
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_match(/turbo-stream action="append" target="messages"/, response.body)
    assert_match(%r{target="chat-title"><template>hi</template>}, response.body)

    # SPEC 005: while the model answers, the message goes to the chat right away, without a new job.
    assert_no_enqueued_jobs do
      post conversation_messages_path(conversation), params: { content: "again" }, as: :turbo_stream
    end
    assert_response :success
    assert_match(/turbo-stream action="append" target="messages"/, response.body)
    assert_match(/waiting/, response.body)
    assert_equal "queued", conversation.messages.last.status
  end

  test "busy composer shows Stop and stop endpoint cancels the pending turn" do
    project = Project.create!(group: Group.create!(name: "G"), name: "P", working_dir: Rails.root.to_s)
    conversation = Conversation.create!(project: project, mode: "single", provider_key: "claude_code")

    post stop_conversation_path(conversation)
    assert_response :no_content

    _user, assistant = ConversationTurn.start(conversation, "hi")
    get conversation_path(conversation)
    assert_select "#composer button.stop[formaction=?]", stop_conversation_path(conversation)

    post stop_conversation_path(conversation)
    assert_response :no_content
    ConversationTurn.new(assistant).run
    assert_equal ConversationTurn::STOPPED_NOTE, assistant.reload.content
  end

  test "assistant markdown is rendered, user text is not" do
    project = Project.create!(group: Group.create!(name: "G"), name: "P", working_dir: Rails.root.to_s)
    conversation = Conversation.create!(project: project, mode: "single", provider_key: "claude_code")
    conversation.messages.create!(role: "user", content: "**not bold**")
    conversation.messages.create!(role: "assistant", content: "**bold**")
    get conversation_path(conversation)
    assert_select ".msg.assistant .markdown strong", "bold"
    assert_select ".msg.user .content", /\A\*\*not bold\*\*/
    assert_select ".msg.user .content strong", 0
  end

  test "directory completion returns JSON for local requests" do
    get directories_path, params: { q: Rails.root.join("ap").to_s }
    assert_response :success
    data = response.parsed_body
    assert_equal Dir.home, data["home"]
    assert_includes data["paths"], Rails.root.join("app").to_s
  end

  test "directory completion is forbidden for non-local requests" do
    get directories_path, params: { q: "/" }, env: { "REMOTE_ADDR" => "10.1.2.3" }
    assert_response :forbidden
  end

  test "project form has path completion wired up" do
    group = Group.create!(name: "G")
    get new_project_path(group_id: group.id)
    assert_select "[data-controller=path-complete] input[list=working-dir-suggestions]"
  end

  test "invalid project shows errors" do
    group = Group.create!(name: "G")
    post projects_path, params: { project: { group_id: group.id, name: "X", working_dir: "/nie/ma/takiego",
                                             permission_mode: "acceptEdits" } }
    assert_response :unprocessable_entity
    assert_select ".errors", /does not exist/
  end

  test "deleting a group removes its projects" do
    group = Group.create!(name: "G")
    Project.create!(group: group, name: "P", working_dir: Rails.root.to_s)
    delete group_path(group), headers: { "Referer" => groups_url }
    assert_redirected_to groups_url
    assert_equal 0, Project.count
  end
end
