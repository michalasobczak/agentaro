# Live "who is thinking / writing" labels under the thread.
module ActivityHelper
  # `live`: the answer being streamed (its text is only saved at the end of the turn).
  def activity_items(conversation, live: nil)
    if conversation.channel?
      conversation.participants.reject(&:muted?).filter_map do |p|
        state = { "thinking" => "thinking", "speaking" => "writing" }[p.state]
        { name: p.name, color: p.color_index, state: state } if state
      end
    else
      conversation.messages.pending.where(role: "assistant").map do |m|
        m = live if live && live.id == m.id
        { name: CliProvider.find_by(key: m.provider.presence || conversation.provider_key)&.name || conversation.provider_key,
          color: 0, state: m.content.present? ? "writing" : "thinking" }
      end
    end
  end
end
