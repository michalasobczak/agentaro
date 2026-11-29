class ConversationTurnJob < ApplicationJob
  # Odpowiedz HTTP (dodanie wiadomosci do strony) musi dotrzec do przegladarki przed
  # pierwszym broadcastem, inaczej szybki blad CLI moglby zginac.
  START_DELAY = 1.second

  queue_as :default

  def perform(assistant_id)
    assistant = Message.find_by(id: assistant_id)
    return unless assistant&.pending?
    ConversationTurn.new(assistant).run
  end
end
