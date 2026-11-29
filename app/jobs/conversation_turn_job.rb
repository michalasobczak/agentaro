class ConversationTurnJob < ApplicationJob
  # The HTTP response (adding the message to the page) must reach the browser before
  # the first broadcast, otherwise a fast CLI error could be lost.
  START_DELAY = 1.second

  queue_as :default

  def perform(assistant_id)
    assistant = Message.find_by(id: assistant_id)
    return unless assistant&.pending?
    # Detached: a long CLI turn must not block code reloading (config/initializers/runtime.rb).
    AgentaroRuntime.detach("turn-#{assistant.id}") { ConversationTurn.new(assistant).run }
  end
end
