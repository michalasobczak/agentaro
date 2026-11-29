module Discussion
  # Channel parts replaced live: the participant bar and the Stop button.
  module Broadcasts
    module_function

    def participants(conversation, broadcaster = Turbo::StreamsChannel)
      broadcaster.broadcast_replace_to(conversation, target: "participants-bar", partial: "channels/participants",
                                                     locals: { conversation: conversation })
    end

    def status(conversation, broadcaster = Turbo::StreamsChannel)
      broadcaster.broadcast_replace_to(conversation, target: "turn-status", partial: "conversations/turn_status",
                                                     locals: { conversation: conversation })
    end
  end
end
