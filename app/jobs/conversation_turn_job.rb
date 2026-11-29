class ConversationTurnJob < ApplicationJob
  queue_as :default

  def perform(assistant_id)
    assistant = Message.find_by(id: assistant_id)
    return unless assistant&.pending?
    ConversationTurn.new(assistant).run
  end
end
