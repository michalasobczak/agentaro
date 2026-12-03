class DiscussionAnalysisJob < ApplicationJob
  queue_as :default

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return unless message&.pending? && message.analysis?
    AgentaroRuntime.detach("analysis-#{message.id}") do
      Discussion::Analysis.new(message).run
      Summaries.request(message.conversation) # SPEC 016
    end
  end
end
