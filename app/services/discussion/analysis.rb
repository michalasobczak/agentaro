module Discussion
  # A card written by one CLI over the whole thread in a fresh, unsaved CLI session:
  # cross-analysis on demand (SPEC 009 G7) or the Conclusion of /conclude (SPEC 010 G2).
  # It is never sent to participants as a turn of theirs.
  class Analysis
    def self.start(channel, provider_key, kind: "analysis")
      provider = CliProvider.enabled.find_by(key: provider_key) || CliProvider.enabled.find_by(key: "claude_code") ||
                 CliProvider.enabled.first
      raise ConversationTurn::Invalid, "No CLI is enabled." unless provider
      model = channel.participants.find_by(provider_key: provider.key)&.effective_model || provider.default_model
      channel.messages.create!(role: "assistant", kind: kind, content: "", status: "pending",
                               provider: provider.key, model: model)
    end

    def initialize(message, focus: nil, broadcaster: Turbo::StreamsChannel)
      @message = message
      @channel = message.conversation
      @focus = focus
      @writer = MessageWriter.new(message, broadcaster: broadcaster)
    end

    def run
      provider = CliProvider.find_by!(key: @message.provider)
      adapter = Cli::Registry.build(provider)
      session_id = SecureRandom.uuid if adapter.class.assigns_session_id?
      prompt = if @message.conclusion?
                 Prompt.conclusion(@channel, @focus, provider_key: @message.provider)
               else
                 Prompt.analysis(@channel, provider_key: @message.provider)
               end
      adapter.stream(prompt: prompt, cwd: @channel.project.working_dir,
                     session_id: session_id, resume: false, model: @message.model,
                     permission_mode: @channel.project.permission_mode,
                     system_prompt: Instructions.build(@channel.project, provider.key)) { |e| @writer.handle(e) }
      @writer.finish!
    rescue StandardError => e
      @writer.finish!(error: "CLI error: #{e.message}")
    end
  end
end
