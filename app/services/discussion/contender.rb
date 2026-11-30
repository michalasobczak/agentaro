module Discussion
  # One participant's CLI turn inside a race for the floor (SPEC 009).
  # Text is buffered until it is clear whether the participant passes or speaks; the first
  # real text claims the floor through the race. A winner streams into a new message,
  # a loser stops its CLI at once.
  class Contender
    PASS_RE = /\A\W*PASS\W*\z/i
    DECIDE_AFTER = 6 # characters of real text needed to tell "PASS" from a statement

    attr_reader :participant, :outcome, :message

    def initialize(race, participant, upto:, instruction: Prompt::DECIDE)
      @instruction = instruction
      @race = race
      @participant = participant
      @conversation = race.conversation
      @upto = upto
      @committed = +""
      @live = +""
      @tools = []
      @outcome = nil # :speaker, :pass, :lost, :error
      @got_output = false
    end

    def run
      attempt
    ensure
      @race.finished(self)
    end

    def attempt(retried: false)
      @race.set_state(@participant, "thinking")
      provider = @participant.provider
      model = @participant.effective_model
      @session = @conversation.cli_sessions.find_or_initialize_by(provider_key: provider.key)
      adapter = Cli::Registry.build(provider)
      resume = @session.session_id.present?
      @used_session_id = @session.session_id || (SecureRandom.uuid if adapter.class.assigns_session_id?)

      combined = Prompt.system_prompt(@conversation, @participant)
      text = Instructions.deliver(adapter.class, @session, combined: combined, resume: resume,
                                  legacy: Prompt.system_prompt(@conversation, @participant, cli: false),
                                  prompt: Prompt.for_participant(@conversation, @session, upto: @upto, instruction: @instruction))
      adapter.stream(prompt: text,
                     cwd: @conversation.project.working_dir, session_id: @used_session_id, resume: resume,
                     model: model, permission_mode: @conversation.project.permission_mode,
                     system_prompt: combined,
                     on_spawn: ->(pid) { @race.spawned(self, pid) }) { |event| handle(event) }
      decide(final: true)
      finish
    rescue Cli::Base::Error => e
      # A session that cannot be resumed (e.g. the CLI was stopped before saving it) starts over.
      if resume && !@got_output && !retried && !@race.cancelled? && @outcome != :lost
        @session.update!(session_id: nil, last_seen_message_id: nil) if @session.persisted?
        @session.session_id = nil
        @session.last_seen_message_id = nil
        return attempt(retried: true)
      end
      fail_with(e.message)
    rescue StandardError => e
      Rails.logger.error("[Discussion] #{e.class}: #{e.message}\n#{e.backtrace&.first(8)&.join("\n")}")
      fail_with("#{e.class}: #{e.message}")
    end

    def speaker? = @outcome == :speaker

    private

    def handle(event)
      case event.type
      when :session then @reported_session_id = event.text
      when :text_delta
        @got_output = true
        @writer ? @writer.handle(event) : (@live << event.text.to_s)
      when :text
        @got_output = true
        if @writer
          @writer.handle(event)
        else
          @committed = [@committed.presence, event.text.presence].compact.join("\n\n")
          @live = +""
        end
      when :tool_call, :tool_result, :tool_denied
        @got_output = true
        @writer ? @writer.handle(event) : (@tools << event)
      end
      decide unless @outcome
    end

    def buffered = [@committed.presence, @live.presence].compact.join("\n\n")

    def decide(final: false)
      return if @outcome
      text = buffered.strip
      return @outcome = :pass if final && (text.empty? || text.match?(PASS_RE))
      return if text.empty?
      if text.match?(PASS_RE)
        @outcome = :pass if final || text.length > "PASS.".length
        return
      end
      return if !final && text.length < DECIDE_AFTER && "PASS".start_with?(text.upcase.gsub(/\W/, ""))
      claim
    end

    def claim
      if @race.claim(self)
        @outcome = :speaker
        @race.set_state(@participant, "speaking")
        msg = @conversation.messages.create!(role: "assistant", content: "", status: "pending",
                                             provider: @participant.provider_key, model: @participant.effective_model)
        @race.appended(msg)
        @writer = MessageWriter.new(msg, broadcaster: @race.broadcaster)
        @message = msg
        @tools.each { |e| @writer.handle(e) }
        @writer.handle(Cli::Base::Event.new(type: :text, text: @committed)) if @committed.present?
        @writer.handle(Cli::Base::Event.new(type: :text_delta, text: @live)) if @live.present?
      else
        @outcome = :lost
        @race.stop_contender(self)
      end
    end

    def finish
      @outcome ||= :pass
      case @outcome
      when :speaker
        @writer.finish!(note: @race.stop_note)
        save_session(last_seen: @message.id)
        @race.set_state(@participant, "idle")
      when :pass
        save_session(last_seen: @upto) unless @race.cancelled? && !@got_output
        @race.set_state(@participant, "passed")
      when :lost
        save_session(last_seen: nil, discarded: true)
        @race.set_state(@participant, "idle")
      end
    end

    def fail_with(error)
      if @writer
        @writer.finish!(note: @race.stop_note, error: (@race.cancelled? ? nil : "CLI error: #{error}"))
        save_session(last_seen: @message.id)
        @race.set_state(@participant, "idle")
      elsif @outcome == :lost || @race.cancelled? || @race.taken_by_other?(self)
        @outcome = :lost
        save_session(last_seen: nil, discarded: true)
        @race.set_state(@participant, "idle")
      else
        @outcome = :error
        @error = error
        Rails.logger.warn("[Discussion] #{@participant.provider_key}: #{error}")
        @race.set_state(@participant, "error")
      end
    end

    attr_reader :error
    public :error

    # A session exists only once the CLI produced output (as in single conversations).
    # last_seen: nil keeps the old value (a loser has not necessarily stored what it read).
    def save_session(last_seen:, discarded: false)
      return unless @got_output
      @session.session_id = @reported_session_id.presence || @session.session_id || @used_session_id
      @session.last_seen_message_id = last_seen if last_seen
      @session.draft_discarded = discarded
      @session.save!
    end
  end
end
