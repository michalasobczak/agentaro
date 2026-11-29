class DiscussionRaceJob < ApplicationJob
  queue_as :default

  def perform(conversation_id, generation, forced = [])
    Discussion::Race.run_scheduled(conversation_id, generation, forced)
  end
end
