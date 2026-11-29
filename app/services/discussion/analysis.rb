module Discussion
  # Cross-analysis on demand (SPEC 009 G7): one turn over the whole thread in a fresh,
  # unsaved CLI session, stored as an "Analysis" message. It is never sent to participants.
  class Analysis
    def self.start(channel, provider_key)
      provider = CliProvider.enabled.find_by(key: provider_key) || CliProvider.enabled.find_by(key: "claude_code") ||
                 CliProvider.enabled.first
      raise ConversationTurn::Invalid, "No CLI is enabled." unless provider
      model = channel.participants.find_by(provider_key: provider.key)&.effective_model || provider.default_model
      channel.messages.create!(role: "assistant", kind: "analysis", content: "", status: "pending",
                               provider: provider.key, model: model)
    end

    def initialize(message, broadcaster: Turbo::StreamsChannel)
      @message = message
      @channel = message.conversation
      @writer = MessageWriter.new(message, broadcaster: broadcaster)
    end

    def run
      provider = CliProvider.find_by!(key: @message.provider)
      adapter = Cli::Registry.build(provider)
      session_id = SecureRandom.uuid if adapter.class.assigns_session_id?
      adapter.stream(prompt: Prompt.analysis(@channel), cwd: @channel.project.working_dir,
                     session_id: session_id, resume: false, model: @message.model,
                     permission_mode: @channel.project.permission_mode,
                     system_prompt: @channel.project.shared_instructions) { |e| @writer.handle(e) }
      @writer.finish!
    rescue StandardError => e
      @writer.finish!(error: "CLI error: #{e.message}")
    end
  end
end
