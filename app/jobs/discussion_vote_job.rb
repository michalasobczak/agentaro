class DiscussionVoteJob < ApplicationJob
  queue_as :default

  def perform(conversation_id, command_message_id)
    conversation = Conversation.find_by(id: conversation_id)
    return unless conversation&.phase == "voting" && conversation.phase_message_id == command_message_id
    command = Discussion::Commands.parse(conversation.messages.find(command_message_id).content, conversation)
    AgentaroRuntime.detach("vote-#{conversation.id}") do
      Discussion::Vote.new(conversation, question: command&.args).run
    end
  end
end
