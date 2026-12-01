# A turn in single-model mode (SPEC 002, SPEC 005).
#
#   ConversationTurn.start(conversation, text)  - synchronous: stores the user message.
#       When the model is idle it also creates an empty assistant message (pending) -> [user, assistant].
#       When the model is answering, the message goes to the chat right away with status "queued"
#       and is delivered in the next turn -> [user, nil]. The user is never blocked.
#   ConversationTurn.new(assistant).run         - in a job: runs the CLI, stores the result,
#       streams changes to the UI (Turbo Streams), and finally starts a turn for messages
#       that arrived in the meantime.
class ConversationTurn
  class Invalid < StandardError; end

  BROADCAST_INTERVAL = 0.1 # s, limits how often text fragments are broadcast
  STOP_GRACE = 3           # s between SIGINT and SIGTERM when stopping (SPEC 004)
  STOPPED_NOTE = "⏹ Stopped."

  # In-process registry of running turns: assistant_id => { pid:, cancelled: }.
  # Enough for a single server process (Puma without workers) - see SPEC 004, out of scope.
  REGISTRY = AgentaroRuntime::TURNS # survives code reloads (config/initializers/runtime.rb)
  REGISTRY_LOCK = AgentaroRuntime::TURNS_LOCK

  # Stops a turn. Also works before the job has started: the flag stays in the
  # registry and run finishes without spawning the CLI.
  def self.cancel(assistant_id)
    pid = REGISTRY_LOCK.synchronize do
      entry = (REGISTRY[assistant_id] ||= { pid: nil, cancelled: false })
      entry[:cancelled] = true
      entry[:pid]
    end
    interrupt(assistant_id, pid) if pid
  end

  def self.running_pid(assistant_id)
    REGISTRY_LOCK.synchronize { REGISTRY.dig(assistant_id, :pid) }
  end

  # SIGINT (like Ctrl+C, lets the CLI save the session), then SIGTERM after STOP_GRACE -
  # only if the same pid is still registered for this turn.
  def self.interrupt(assistant_id, pid)
    begin
      Process.kill("INT", -pid) # the CLI process group (Cli::Base)
    rescue Errno::ESRCH, Errno::EPERM
      return
    end
    Thread.new do
      sleep STOP_GRACE
      if running_pid(assistant_id) == pid
        begin
          Process.kill("TERM", -pid)
        rescue Errno::ESRCH, Errno::EPERM
          nil
        end
      end
    end
  end

  def self.start(conversation, content)
    content = content.to_s.strip
    raise Invalid, "Empty message" if content.empty?
    raise Invalid, "This conversation is archived — restore it to continue" if conversation.archived?

    conversation.with_lock do
      # A conversation without a title gets one from its first message.
      conversation.update!(title: content.squish.truncate(60)) if conversation.title.blank?
      if conversation.busy?
        [conversation.messages.create!(role: "user", content: content, status: "queued"), nil]
      else
        user = conversation.messages.create!(role: "user", content: content)
        assistant = conversation.messages.create!(role: "assistant", content: "", status: "pending")
        [user, assistant]
      end
    end
  end

  # Synchronous start + run (console, tests).
  def self.call(conversation, content, broadcaster: Turbo::StreamsChannel)
    _user, assistant = start(conversation, content)
    new(assistant, broadcaster: broadcaster).run
  end

  def initialize(assistant, broadcaster: Turbo::StreamsChannel)
    @assistant = assistant
    @broadcaster = broadcaster
    @conversation = assistant.conversation
    @committed = +""
    @live = +""
    @got_output = false
    @last_broadcast_at = 0.0
  end

  def run
    register
    return finish_stopped if cancelled?

    project = @conversation.project
    provider = @conversation.provider
    model = @conversation.effective_model
    # The answer is labelled with its author from the start (SPEC 006 G5).
    @assistant.update!(provider: provider.key, model: model)

    # One CLI session per (conversation, CLI) (SPEC 006 G3).
    @session = @conversation.cli_sessions.find_or_initialize_by(provider_key: provider.key)
    adapter = Cli::Registry.build(provider)
    resume = @session.session_id.present?
    session_id = @session.session_id
    session_id ||= SecureRandom.uuid if adapter.class.assigns_session_id?
    @used_session_id = session_id

    combined = Instructions.build(project, provider.key)
    text = Instructions.deliver(adapter.class, @session, combined: combined,
                                legacy: Instructions.build(project, provider.key, cli: false),
                                prompt: prompt, resume: resume)
    adapter.stream(prompt: text, cwd: project.working_dir,
                   session_id: session_id, resume: resume, model: model,
                   permission_mode: project.permission_mode,
                   system_prompt: combined,
                   on_spawn: ->(pid) { spawned(pid) }) { |event| handle(event) }

    @assistant.content = @committed.presence || "(no answer)"
    @assistant.status = "ok"
    @assistant
  rescue Cli::Base::Error => e
    cancelled? ? finish_stopped : fail_with("CLI error: #{e.message}")
  rescue StandardError => e
    Rails.logger.error("[ConversationTurn] #{e.class}: #{e.message}\n#{e.backtrace&.first(10)&.join("\n")}")
    fail_with("Application error: #{e.class}: #{e.message}")
  ensure
    unregister
    # The CLI session only exists once the CLI actually produced something; from then on
    # this CLI has seen the thread up to and including this answer (SPEC 006 G4).
    if @session && @got_output
      @session.session_id = @reported_session_id.presence || @session.session_id || @used_session_id
      @session.last_seen_message_id = @assistant.id
      @session.save!
    end

    # Under the lock: finishing this turn and taking over queued messages must be
    # atomic with respect to ConversationTurn.start, otherwise two turns could run at once.
    delivered = []
    next_assistant = nil
    @conversation.with_lock do
      @assistant.save!
      delivered = @conversation.messages.where(role: "user", status: "queued").to_a
      if delivered.any?
        delivered.each { |m| m.update!(status: "ok") }
        next_assistant = @conversation.messages.create!(role: "assistant", content: "", status: "pending")
      end
    end

    broadcast(force: true)
    if next_assistant
      delivered.each { |m| broadcast_message(m) }
      @broadcaster.broadcast_append_to(@conversation, target: "messages",
                                       partial: "messages/message", locals: { message: next_assistant })
      ConversationTurnJob.set(wait: ConversationTurnJob::START_DELAY).perform_later(next_assistant.id)
    end
    broadcast_turn_status
  end

  private

  CATCH_UP_HEADER = "Conversation so far that you have not seen (authors in brackets):"
  CATCH_UP_FOOTER = "New message from the user:"

  # The new message(s): all user messages since the previous answer (several if the user
  # wrote during the previous turn). If this CLI has not seen part of the thread (it is new
  # to the conversation, or another CLI answered meanwhile), that part comes first as a
  # transcript labelled by author (SPEC 006 G4).
  def prompt
    previous = @conversation.messages.where(role: "assistant").where("id < ?", @assistant.id).maximum(:id) || 0
    new_text = @conversation.messages.where(role: "user").where("id > ? AND id < ?", previous, @assistant.id)
                            .order(:id).pluck(:content).join("\n\n")

    seen = @session&.last_seen_message_id || 0
    missed = @conversation.messages.where(role: %w[user assistant], status: "ok")
                          .where("id > ? AND id <= ?", seen, previous)
                          .where.not(content: [nil, ""]).order(:id).to_a
    return new_text if missed.empty?

    transcript = missed.map { |m| "[#{m.author_label}]\n#{m.content}" }.join("\n\n")
    "#{CATCH_UP_HEADER}\n\n#{transcript}\n\n---\n\n#{CATCH_UP_FOOTER}\n\n#{new_text}"
  end

  def register
    REGISTRY_LOCK.synchronize { REGISTRY[@assistant.id] ||= { pid: nil, cancelled: false } }
  end

  def unregister
    REGISTRY_LOCK.synchronize { REGISTRY.delete(@assistant.id) }
  end

  def cancelled?
    REGISTRY_LOCK.synchronize { REGISTRY.dig(@assistant.id, :cancelled) } || false
  end

  # Stop may have arrived between the cancelled? check and the process start.
  def spawned(pid)
    stop_now = REGISTRY_LOCK.synchronize do
      entry = (REGISTRY[@assistant.id] ||= { pid: nil, cancelled: false })
      entry[:pid] = pid
      entry[:cancelled]
    end
    self.class.interrupt(@assistant.id, pid) if stop_now
  end

  def finish_stopped
    @assistant.content = [display_text.presence, STOPPED_NOTE].compact.join("\n\n")
    @assistant.status = "ok"
    @assistant
  end

  def fail_with(text)
    @assistant.content = [@committed.presence, text].compact.join("\n\n")
    @assistant.status = "error"
    @assistant
  end

  def handle(event)
    case event.type
    when :session
      @reported_session_id = event.text
    when :text_delta
      @got_output = true
      @live << event.text.to_s
      broadcast
    when :text
      @got_output = true
      @committed = [@committed.presence, event.text.presence].compact.join("\n\n")
      @live = +""
      @assistant.update!(content: @committed)
      broadcast(force: true)
    when :tool_call
      @got_output = true
      @assistant.tool_calls.create!(name: event.name, call_id: event.call_id,
                                    arguments: event.arguments, status: "requested")
      broadcast(force: true)
    when :tool_result
      @assistant.tool_calls.find_by(call_id: event.call_id)&.update!(result: event.text, status: event.status)
      broadcast(force: true)
    when :tool_denied
      call = @assistant.tool_calls.find_by(call_id: event.call_id)
      if call
        call.update!(status: "denied")
      else
        @assistant.tool_calls.create!(name: event.name.presence || "?", call_id: event.call_id,
                                      arguments: event.arguments, status: "denied")
      end
      broadcast(force: true)
    end
  end

  def display_text
    [@committed.presence, @live.presence].compact.join("\n\n")
  end

  def broadcast(force: false)
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    return if !force && now - @last_broadcast_at < BROADCAST_INTERVAL
    @last_broadcast_at = now

    @assistant.content = display_text if @assistant.pending?
    @assistant.tool_calls.reset
    if @assistant.pending? && @assistant.content.present? && !@writing_shown
      @writing_shown = true
      broadcast_activity
    end
    @broadcaster.broadcast_replace_to(
      @conversation,
      target: ActionView::RecordIdentifier.dom_id(@assistant),
      partial: "messages/message",
      locals: { message: @assistant }
    )
  end

  def broadcast_message(message)
    @broadcaster.broadcast_replace_to(
      @conversation, target: ActionView::RecordIdentifier.dom_id(message),
      partial: "messages/message", locals: { message: message }
    )
  end

  # Only the status bar (Stop) is replaced, never the text field - typed text is never lost.
  def broadcast_turn_status
    @broadcaster.broadcast_replace_to(
      @conversation, target: "turn-status",
      partial: "conversations/turn_status", locals: { conversation: @conversation }
    )
    broadcast_activity
  end

  # "Claude Code is thinking / writing" under the thread; the pending message is not saved while it
  # streams, so the label is built from the in-memory answer.
  def broadcast_activity
    @broadcaster.broadcast_replace_to(
      @conversation, target: "activity",
      partial: "conversations/activity", locals: { conversation: @conversation, live: @assistant }
    )
  end
end
