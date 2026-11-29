module ChannelsHelper
  # Author color of a channel message: the participant's position (SPEC 009 G5).
  def channel_author_class(message)
    return nil unless message.role == "assistant" && !message.analysis?
    participant = message.conversation.participants.find { |p| p.provider_key == message.provider }
    participant ? "author author-#{participant.color_index}" : "author"
  end
end
