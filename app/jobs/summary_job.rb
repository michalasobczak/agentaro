# SPEC 016: writes a channel's due Summary entries (parts, then folds into hours, blocks and days).
class SummaryJob < ApplicationJob
  queue_as :default

  # `at`: the due time it was scheduled for (seconds since the epoch); nil runs regardless.
  def perform(conversation_id, at = nil)
    AgentaroRuntime.detach("summaries-#{conversation_id}") { Summaries.run(conversation_id, at: at) }
  end
end
