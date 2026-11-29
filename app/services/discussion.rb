# SPEC 009: discussion channels - entry points used by controllers.
module Discussion
  module_function

  # A new channel with every enabled CLI and its remembered default model (decision 1).
  def create_channel!(project)
    providers = CliProvider.enabled.order(:name).to_a
    raise ConversationTurn::Invalid, "No CLI is enabled." if providers.empty?
    Conversation.transaction do
      channel = Conversation.create!(project: project, mode: "channel", provider_key: providers.first.key)
      providers.each_with_index do |p, i|
        channel.participants.create!(provider_key: p.key, model: p.default_model, position: i)
      end
      channel
    end
  end

  # The owner's message goes into the thread at once; whatever runs is interrupted and a new
  # race starts with the message included. @mentions speak first, in the order mentioned.
  def post!(channel, content, broadcaster: Turbo::StreamsChannel)
    content = content.to_s.strip
    raise ConversationTurn::Invalid, "Empty message" if content.empty?
    raise ConversationTurn::Invalid, "This channel is archived — restore it to continue" if channel.archived?

    Race.stop(channel.id, note: Race::INTERRUPTED_NOTE)
    message = channel.with_lock do
      channel.update!(title: content.squish.truncate(60)) if channel.title.blank?
      channel.messages.create!(role: "user", content: content)
    end
    channel.participants.each { |p| p.update!(state: "idle") }
    Broadcasts.participants(channel, broadcaster)
    Race.start_later(channel, forced: mentions(channel, content), broadcaster: broadcaster)
    message
  end

  # "@codex what do you think, @claude?" -> ["codex", "claude_code"] (decision 4).
  def mentions(channel, content)
    by_handle = channel.participants.index_by(&:handle)
    content.scan(/(?<![\w@])@([a-z][\w-]*)/i).flatten.map(&:downcase)
           .filter_map { |h| by_handle[h]&.provider_key }.uniq
  end

  def stop!(channel)
    Race.stop(channel.id)
    channel.participants.each { |p| p.update!(state: "idle") unless p.state == "error" }
    Broadcasts.participants(channel)
    Broadcasts.status(channel)
  end
end
