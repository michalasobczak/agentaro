module Discussion
  # Streams CLI events into one assistant message and broadcasts it to the channel
  # (same rules as ConversationTurn: committed text blocks + live deltas, throttled).
  class MessageWriter
    BROADCAST_INTERVAL = 0.1

    attr_reader :message

    def initialize(message, broadcaster:)
      @message = message
      @broadcaster = broadcaster
      @committed = +""
      @live = +""
      @last_broadcast_at = 0.0
    end

    def text = [@committed.presence, @live.presence].compact.join("\n\n")

    def handle(event)
      case event.type
      when :text_delta
        @live << event.text.to_s
        broadcast
      when :text
        @committed = [@committed.presence, event.text.presence].compact.join("\n\n")
        @live = +""
        broadcast(force: true)
      when :tool_call
        @message.tool_calls.create!(name: event.name.presence || "?", call_id: event.call_id,
                                    arguments: event.arguments, status: "requested")
        broadcast(force: true)
      when :tool_result
        @message.tool_calls.find_by(call_id: event.call_id)&.update!(result: event.text, status: event.status)
        broadcast(force: true)
      when :tool_denied
        call = @message.tool_calls.find_by(call_id: event.call_id)
        call ? call.update!(status: "denied") : @message.tool_calls.create!(name: event.name.presence || "?", call_id: event.call_id, arguments: event.arguments, status: "denied")
        broadcast(force: true)
      end
    end

    # note: appended on stop/interrupt; error: the CLI failed.
    def finish!(note: nil, error: nil)
      body = [text.presence, note, error].compact.join("\n\n")
      @message.update!(content: body.presence || "(no answer)", status: error ? "error" : "ok")
      broadcast(force: true)
    end

    def broadcast(force: false)
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      return if !force && now - @last_broadcast_at < BROADCAST_INTERVAL
      @last_broadcast_at = now
      @message.content = text if @message.pending?
      @message.tool_calls.reset
      @broadcaster.broadcast_replace_to(@message.conversation, target: ActionView::RecordIdentifier.dom_id(@message),
                                        partial: "messages/message", locals: { message: @message })
    end
  end
end
