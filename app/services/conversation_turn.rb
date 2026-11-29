# Tura w trybie jednego modelu (SPEC 002).
#
#   ConversationTurn.start(conversation, text)  - synchronicznie: zapisuje wiadomosc
#                                                 uzytkownika i pusty komunikat asystenta (pending)
#   ConversationTurn.new(assistant).run         - w jobie: uruchamia CLI, zapisuje wynik
#                                                 i na biezaco wysyla zmiany do UI (Turbo Streams)
class ConversationTurn
  class Invalid < StandardError; end
  class Busy < StandardError; end

  BROADCAST_INTERVAL = 0.1 # s, ogranicza czestotliwosc broadcastow fragmentow tekstu
  STOP_GRACE = 3           # s miedzy SIGINT a SIGTERM przy przerwaniu (SPEC 004)
  STOPPED_NOTE = "⏹ Przerwano."

  # Rejestr trwajacych tur w pamieci procesu: assistant_id => { pid:, cancelled: }.
  # Wystarcza dla jednego procesu serwera (Puma bez workerow) - zob. SPEC 004, poza zakresem.
  REGISTRY = {}
  REGISTRY_LOCK = Mutex.new

  # Przerywa ture. Dziala tez, gdy job jeszcze nie wystartowal: znacznik zostaje
  # w rejestrze, a run konczy sie bez uruchamiania CLI.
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

  # SIGINT (jak Ctrl+C, CLI moze zapisac sesje), po STOP_GRACE SIGTERM - tylko jesli
  # ten sam pid nadal jest zarejestrowany dla tej tury.
  def self.interrupt(assistant_id, pid)
    begin
      Process.kill("INT", pid)
    rescue Errno::ESRCH, Errno::EPERM
      return
    end
    Thread.new do
      sleep STOP_GRACE
      if running_pid(assistant_id) == pid
        begin
          Process.kill("TERM", pid)
        rescue Errno::ESRCH, Errno::EPERM
          nil
        end
      end
    end
  end

  def self.start(conversation, content)
    content = content.to_s.strip
    raise Invalid, "Pusta wiadomość" if content.empty?

    conversation.with_lock do
      raise Busy, "Model jeszcze odpowiada w tej rozmowie" if conversation.busy?
      user = conversation.messages.create!(role: "user", content: content)
      assistant = conversation.messages.create!(role: "assistant", content: "", status: "pending")
      [user, assistant]
    end
  end

  # Synchronicznie start + run (konsola, testy).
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
    session_id = @conversation.cli_session_id
    resume = session_id.present?
    session_id ||= SecureRandom.uuid

    adapter = Cli::Registry.build(@conversation.provider)
    adapter.stream(prompt: prompt, cwd: project.working_dir,
                   session_id: session_id, resume: resume,
                   permission_mode: project.permission_mode,
                   system_prompt: project.shared_instructions,
                   on_spawn: ->(pid) { spawned(pid) }) { |event| handle(event) }

    @assistant.content = @committed.presence || "(brak odpowiedzi)"
    @assistant.status = "ok"
    @assistant
  rescue Cli::Base::Error => e
    cancelled? ? finish_stopped : fail_with("Błąd CLI: #{e.message}")
  rescue StandardError => e
    Rails.logger.error("[ConversationTurn] #{e.class}: #{e.message}\n#{e.backtrace&.first(10)&.join("\n")}")
    fail_with("Błąd aplikacji: #{e.class}: #{e.message}")
  ensure
    unregister
    # Sesja CLI istnieje dopiero, gdy CLI faktycznie cos wyprodukowalo.
    if !resume && @got_output && session_id
      @conversation.update_column(:cli_session_id, session_id)
    end
    @assistant.save!
    broadcast(force: true)
    broadcast_composer
  end

  private

  def prompt
    @conversation.messages.where(role: "user").where("id < ?", @assistant.id).last&.content.to_s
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

  # Stop mogl przyjsc miedzy sprawdzeniem cancelled? a uruchomieniem procesu.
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
    @broadcaster.broadcast_replace_to(
      @conversation,
      target: ActionView::RecordIdentifier.dom_id(@assistant),
      partial: "messages/message",
      locals: { message: @assistant }
    )
  end

  def broadcast_composer
    @broadcaster.broadcast_replace_to(
      @conversation, target: "composer",
      partial: "conversations/composer", locals: { conversation: @conversation }
    )
  end
end
