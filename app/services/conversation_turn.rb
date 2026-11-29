# Jedna tura w trybie jednego modelu: zapisuje wiadomosc uzytkownika,
# uruchamia adapter CLI i zapisuje odpowiedz asystenta oraz wywolania narzedzi.
class ConversationTurn
  def initialize(conversation, content)
    @conversation = conversation
    @content = content.to_s.strip
  end

  def call
    raise ArgumentError, "pusta wiadomosc" if @content.empty?

    provider = @conversation.provider
    prompt = build_prompt
    @conversation.messages.create!(role: "user", content: @content)
    assistant = @conversation.messages.create!(role: "assistant", content: "", status: "ok")

    adapter = Cli::Registry.build(provider)
    adapter.stream(prompt: prompt, cwd: @conversation.project.working_dir) do |event|
      handle(assistant, event)
    end
    assistant.update!(content: "(brak odpowiedzi)") if assistant.content.blank? && assistant.status == "ok"
    assistant
  rescue Cli::Base::Error => e
    assistant ||= @conversation.messages.create!(role: "assistant", content: "")
    assistant.update!(status: "error", content: "Błąd CLI: #{e.message}")
    assistant
  end

  private

  # Tryb jednego modelu: CLI dostaje historie rozmowy jako tekst, bo adapter
  # nie trzyma sesji. (Sesje CLI, np. --resume, to przyszle ulepszenie.)
  def build_prompt
    history = @conversation.messages.where(status: "ok").map do |m|
      next if m.content.blank?
      label = m.role == "user" ? "Użytkownik" : "Asystent"
      "#{label}: #{m.content}"
    end.compact
    return @content if history.empty?

    "#{history.join("\n\n")}\n\nUżytkownik: #{@content}"
  end

  def handle(assistant, event)
    case event.type
    when :text
      assistant.content = [assistant.content, event.text].reject(&:blank?).join("\n\n")
      assistant.save!
    when :tool_call
      assistant.tool_calls.create!(name: event.name, call_id: event.call_id,
                                   arguments: event.arguments, status: event.status)
    when :tool_result
      call = assistant.tool_calls.find_by(call_id: event.call_id)
      call&.update!(result: event.text, status: event.status)
    when :done
      assistant.update!(status: "error") if event.status == "error"
    end
  end
end
