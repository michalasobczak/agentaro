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
  # Commands (SPEC 010) are interpreted instead: /stop, /conclude, /vote, @all.
  def post!(channel, content, broadcaster: Turbo::StreamsChannel)
    content = content.to_s.strip
    raise ConversationTurn::Invalid, "Empty message" if content.empty?
    raise ConversationTurn::Invalid, "This channel is archived — restore it to continue" if channel.archived?
    command = Commands.parse(content, channel) # raises Invalid for an unknown /command

    was_voting = channel.phase == "voting"
    Race.stop(channel.id, note: command&.name == "stop" ? Race::STOPPED_NOTE : Race::INTERRUPTED_NOTE)
    message = channel.with_lock do
      channel.update!(title: content.squish.truncate(60)) if channel.title.blank?
      kind = "command" if command && command.name != "all"
      channel.messages.create!(role: "user", content: content, kind: kind)
    end
    channel.update!(phase: "discussing", phase_message_id: nil, phase_arg: nil)
    channel.participants.each { |p| p.update!(state: "idle") }
    Broadcasts.participants(channel, broadcaster)
    note!(channel, Vote::CANCELLED_NOTE, broadcaster) if was_voting && command&.name != "vote"

    case command&.name
    when "stop"
      note!(channel, "Discussion stopped by the owner.", broadcaster)
      Broadcasts.status(channel, broadcaster)
    when "conclude"
      channel.update!(phase: "concluding", phase_message_id: message.id, phase_arg: command.target || conclusion_writer(channel))
      Race.start_later(channel, broadcaster: broadcaster)
    when "vote"
      channel.update!(phase: "voting", phase_message_id: message.id)
      DiscussionVoteJob.set(wait: Race::START_DELAY).perform_later(channel.id, message.id)
    when "all"
      Race.start_later(channel, forced: channel.participants.unmuted.map(&:provider_key), broadcaster: broadcaster)
    else
      Race.start_later(channel, forced: mentions(channel, content), broadcaster: broadcaster)
    end
    message
  end

  # Claude Code unless muted (decision 3), else the first unmuted participant.
  def conclusion_writer(channel)
    unmuted = channel.participants.unmuted.to_a
    (unmuted.find { |p| p.provider_key == "claude_code" } || unmuted.first)&.provider_key || "claude_code"
  end

  def note!(channel, text, broadcaster = Turbo::StreamsChannel)
    msg = channel.messages.create!(role: "system", content: text)
    broadcaster.broadcast_append_to(channel, target: "messages", partial: "messages/message", locals: { message: msg })
    msg
  end

  # "@codex what do you think, @claude?" -> ["codex", "claude_code"] (decision 4).
  def mentions(channel, content)
    by_handle = channel.participants.unmuted.index_by(&:handle)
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
