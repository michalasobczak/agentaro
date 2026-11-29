class DiscussionAnalysisJob < ApplicationJob
  queue_as :default

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return unless message&.pending? && message.analysis?
    AgentaroRuntime.detach("analysis-#{message.id}") { Discussion::Analysis.new(message).run }
  end
end
