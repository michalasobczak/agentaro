# SPEC 016: writes the next Summary paragraph of a channel, a few minutes after its material began.
class SummaryJob < ApplicationJob
  queue_as :default

  def perform(conversation_id)
    AgentaroRuntime.detach("summaries-#{conversation_id}") { Summaries.run(conversation_id) }
  end
end
