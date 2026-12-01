module Discussion
  # Channel parts replaced live: the participant bar and the Stop button.
  module Broadcasts
    # Contender threads change states concurrently: a state change and the bar it produces
    # are one step, so the browser never receives an older bar after a newer one.
    BAR_LOCK = Mutex.new

    module_function

    def set_state(participant, state, broadcaster = Turbo::StreamsChannel)
      BAR_LOCK.synchronize do
        participant.update!(state: state)
        render_bar(participant.conversation_id, broadcaster)
      end
    end

    # Every participant of the channel to `state`, except those in `keep` states.
    def set_all(conversation, state, broadcaster = Turbo::StreamsChannel, keep: %w[error])
      BAR_LOCK.synchronize do
        Participant.where(conversation_id: conversation.id).where.not(state: keep).update_all(state: state)
        render_bar(conversation.id, broadcaster)
      end
    end

    def participants(conversation, broadcaster = Turbo::StreamsChannel)
      BAR_LOCK.synchronize { render_bar(conversation.id, broadcaster) }
    end

    def status(conversation, broadcaster = Turbo::StreamsChannel)
      broadcaster.broadcast_replace_to(conversation, target: "turn-status", partial: "conversations/turn_status",
                                                     locals: { conversation: conversation })
    end

    # Rendered from a fresh record: a channel object loaded earlier keeps old participant states.
    def render_bar(conversation_id, broadcaster)
      fresh = Conversation.find(conversation_id)
      broadcaster.broadcast_replace_to(fresh, target: "participants-bar", partial: "channels/participants",
                                              locals: { conversation: fresh })
      broadcaster.broadcast_replace_to(fresh, target: "activity", partial: "conversations/activity",
                                              locals: { conversation: fresh })
    end
  end
end
