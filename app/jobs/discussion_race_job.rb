class DiscussionRaceJob < ApplicationJob
  queue_as :default

  def perform(conversation_id, generation, forced = [])
    # Detached: a race runs CLIs for minutes (config/initializers/runtime.rb).
    AgentaroRuntime.detach("race-#{conversation_id}") do
      Discussion::Race.run_scheduled(conversation_id, generation, forced)
    end
  end
end
