require "test_helper"

class ConversationTurnTest < ActiveSupport::TestCase
  FAKE = Rails.root.join("test/fixtures/files/fake_claude").to_s
  TRANSCRIPT = Rails.root.join("test/fixtures/files/claude_transcript.jsonl").to_s

  setup do
    @group = Group.create!(name: "T")
    @project = Project.create!(group: @group, name: "p", working_dir: Rails.root.to_s)
    @provider = CliProvider.create!(key: "claude_code", name: "Claude", command: FAKE, enabled: true)
    @conversation = Conversation.create!(project: @project, mode: "single", provider_key: "claude_code")
  end

  def with_transcript(path = TRANSCRIPT, exit_code: "0")
    ENV["FAKE_TRANSCRIPT"] = path
    ENV["FAKE_EXIT"] = exit_code
    yield
  ensure
    ENV.delete("FAKE_TRANSCRIPT"); ENV.delete("FAKE_EXIT")
  end

  test "stores user message, assistant text and linked tool call" do
    with_transcript do
      ConversationTurn.new(@conversation, "Co jest w README?").call
    end
    assert_equal %w[user assistant], @conversation.messages.map(&:role)
    assistant = @conversation.messages.last
    assert_equal "ok", assistant.status
    assert_includes assistant.content, "Sprawdze plik."
    call = assistant.tool_calls.sole
    assert_equal "Read", call.name
    assert_equal "ok", call.status
    assert_equal "# Hello", call.result
  end

  test "failing CLI marks assistant message as error" do
    with_transcript(exit_code: "3") do
      ConversationTurn.new(@conversation, "hej").call
    end
    assistant = @conversation.messages.last
    assert_equal "error", assistant.status
    assert_match(/Błąd CLI/, assistant.content)
  end

  test "empty message is rejected" do
    assert_raises(ArgumentError) { ConversationTurn.new(@conversation, "  ").call }
  end
end
