module Discussion
  # One participant answering a fixed instruction in its own CLI session, without a race
  # (SPEC 010 vote phases). Text and tool events are collected; nothing is streamed.
  class Ask
    attr_reader :participant, :error, :events

    def initialize(runner, participant, instruction:, upto:)
      @runner = runner
      @participant = participant
      @conversation = runner.conversation
      @instruction = instruction
      @upto = upto
      @committed = +""
      @live = +""
      @events = []
      @got_output = false
    end

    def text = [@committed.presence, @live.presence].compact.join("\n\n").strip

    def ok? = @error.nil? && text.present?

    def timed_out!(seconds) = @error = "no answer within #{seconds}s"

    def run
      provider = @participant.provider
      session = @conversation.cli_sessions.find_or_initialize_by(provider_key: provider.key)
      adapter = Cli::Registry.build(provider)
      resume = session.session_id.present?
      used = session.session_id || (SecureRandom.uuid if adapter.class.assigns_session_id?)
      reported = nil
      combined = Prompt.system_prompt(@conversation, @participant)
      text = Instructions.deliver(adapter.class, session, combined: combined, resume: resume,
                                  legacy: Prompt.system_prompt(@conversation, @participant, cli: false),
                                  prompt: Prompt.for_participant(@conversation, session, upto: @upto, instruction: @instruction))
      adapter.stream(prompt: text,
                     cwd: @conversation.project.working_dir, session_id: used, resume: resume,
                     model: @participant.effective_model, permission_mode: @conversation.project.permission_mode,
                     system_prompt: combined,
                     on_spawn: ->(pid) { @runner.spawned(self, pid) }) do |event|
        case event.type
        when :session then reported = event.text
        when :text_delta then @got_output = true; @live << event.text.to_s
        when :text
          @got_output = true
          @committed = [@committed.presence, event.text.presence].compact.join("\n\n")
          @live = +""
        when :tool_call, :tool_result, :tool_denied then @got_output = true; @events << event
        end
      end
      if @got_output
        session.update!(session_id: reported.presence || session.session_id || used, # with instructions_digest
                        last_seen_message_id: @upto, draft_discarded: false)
      end
    rescue StandardError => e
      @error = e.message
    ensure
      @runner.finished(self)
    end
  end
end
