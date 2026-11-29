module Discussion
  # A race for the floor in a channel (SPEC 009 section 5).
  #
  # After each new message every eligible participant starts a turn in parallel; the first
  # one whose output begins with real text (not PASS) takes the floor and streams into the
  # channel, the others are stopped at once. When the statement is done the next race is
  # scheduled. When everyone passes, the channel goes quiet until the owner writes.
  #
  # Races are tracked in-process (one Puma process, like ConversationTurn - SPEC 004).
  # A generation counter per channel makes stale scheduled races no-ops after Stop or a
  # new owner message.
  class Race
    MAX_CONSECUTIVE = 2
    MAX_STATEMENTS = 30 # since the owner's last message (decision 3)
    START_DELAY = 1.second
    STOP_GRACE = 3
    STOPPED_NOTE = "⏹ Stopped."
    INTERRUPTED_NOTE = "⏹ Interrupted."
    LIMIT_NOTE = "Paused after #{MAX_STATEMENTS} statements — write a message to continue."

    LOCK = Mutex.new
    RACES = {}      # conversation_id => running race
    SCHEDULED = {}  # conversation_id => generation of the scheduled race
    GENERATION = Hash.new(0)

    class << self
      def running?(conversation_id)
        LOCK.synchronize { RACES.key?(conversation_id) || SCHEDULED.key?(conversation_id) }
      end

      # Schedules the next race (forced: participant keys that speak without a race, in order).
      def start_later(conversation, forced: [], broadcaster: Turbo::StreamsChannel)
        gen = LOCK.synchronize do
          GENERATION[conversation.id] += 1
          SCHEDULED[conversation.id] = GENERATION[conversation.id]
        end
        DiscussionRaceJob.set(wait: START_DELAY).perform_later(conversation.id, gen, forced)
        Broadcasts.status(conversation, broadcaster)
        gen
      end

      # Called by the job: runs only if nothing newer was scheduled or stopped meanwhile.
      def run_scheduled(conversation_id, generation, forced, broadcaster: Turbo::StreamsChannel)
        current = LOCK.synchronize do
          next false unless GENERATION[conversation_id] == generation
          SCHEDULED.delete(conversation_id)
          true
        end
        return unless current
        conversation = Conversation.find_by(id: conversation_id)
        return if conversation.nil? || conversation.archived?
        new(conversation, forced: forced, generation: generation, broadcaster: broadcaster).run
      end

      # Stops the running race (Stop: nothing follows; an owner message schedules a new one).
      def stop(conversation_id, note: STOPPED_NOTE, wait: 10)
        race = LOCK.synchronize do
          GENERATION[conversation_id] += 1
          SCHEDULED.delete(conversation_id)
          RACES[conversation_id]
        end
        race&.cancel!(note)
        race&.wait(wait)
      end

      def statements_since_owner(conversation)
        last_owner = conversation.messages.where(role: "user").maximum(:id) || 0
        statements(conversation).where("id > ?", last_owner)
      end

      def statements(conversation)
        conversation.messages.where(role: "assistant", kind: nil).where.not(status: "pending")
      end

      def reset!
        LOCK.synchronize { RACES.clear; SCHEDULED.clear; GENERATION.clear }
      end
    end

    attr_reader :conversation, :broadcaster, :stop_note

    def initialize(conversation, forced: [], generation: nil, broadcaster: Turbo::StreamsChannel)
      @conversation = conversation
      @forced = Array(forced).dup
      @generation = generation
      @broadcaster = broadcaster
      @lock = Mutex.new
      @pids = {}
      @winner = nil
      @cancelled = false
      @done = Queue.new
    end

    def run
      register
      if (note = limit_note)
        note_once(note)
        return
      end

      speakers = choose
      if speakers.empty?
        conversation.participants.each { |p| set_state(p, "idle") unless p.state == "error" }
        return
      end

      upto = conversation.messages.maximum(:id)
      contenders = speakers.map { |p| Contender.new(self, p, upto: upto) }
      threads = contenders.map do |c|
        Thread.new do
          Rails.application.executor.wrap { c.run }
        end
      end
      threads.each(&:join)

      report_errors(contenders) if @winner.nil?
      schedule_next unless cancelled? || (@winner.nil? && @forced.empty?)
    ensure
      unregister
      Broadcasts.status(conversation, broadcaster)
    end

    # --- called by contenders ---

    def claim(contender)
      winner = @lock.synchronize do
        next false if @cancelled || @winner
        @winner = contender
      end
      return false unless winner
      others = @lock.synchronize { @pids.reject { |c, _| c.equal?(contender) } }
      others.each { |c, pid| interrupt(pid) unless c.outcome == :pass }
      true
    end

    def spawned(contender, pid)
      stop_now = @lock.synchronize do
        @pids[contender] = pid
        @cancelled || (@winner && !@winner.equal?(contender))
      end
      interrupt(pid) if stop_now
    end

    def finished(contender)
      @lock.synchronize { @pids.delete(contender) }
    end

    def stop_contender(contender)
      pid = @lock.synchronize { @pids[contender] }
      interrupt(pid) if pid
    end

    def cancelled? = @lock.synchronize { @cancelled }

    # Someone else took the floor (a stopped loser is not an error).
    def taken_by_other?(contender) = @lock.synchronize { @winner && !@winner.equal?(contender) }

    def cancel!(note)
      pids = @lock.synchronize do
        @cancelled = true
        @stop_note = note
        @pids.values
      end
      pids.each { |pid| interrupt(pid) }
    end

    def wait(seconds)
      @done.pop(timeout: seconds)
    end

    def set_state(participant, state)
      participant.update!(state: state)
      Broadcasts.participants(conversation, broadcaster)
    end

    def appended(message)
      broadcaster.broadcast_append_to(conversation, target: "messages", partial: "messages/message",
                                                    locals: { message: message })
    end

    private

    def register
      LOCK.synchronize { RACES[conversation.id] = self }
    end

    def unregister
      LOCK.synchronize { RACES.delete(conversation.id) if RACES[conversation.id].equal?(self) }
      @done << true
    end

    def limit_note
      LIMIT_NOTE if self.class.statements_since_owner(conversation).count >= MAX_STATEMENTS
    end

    def note_once(text)
      last = conversation.messages.last
      return if last&.role == "system" && last.content == text
      msg = conversation.messages.create!(role: "system", content: text)
      appended(msg)
    end

    # Forced speakers (@mentions) first, one at a time; otherwise everyone eligible.
    def choose
      participants = conversation.participants.select { |p| CliProvider.find_by(key: p.provider_key)&.enabled? }
      if (key = @forced.shift)
        found = participants.find { |p| p.provider_key == key }
        return found ? [found] : choose
      end
      blocked = consecutive_speaker
      participants.reject { |p| p.provider_key == blocked }
    end

    # The participant who made the last MAX_CONSECUTIVE statements in a row (since the owner wrote).
    def consecutive_speaker
      last = self.class.statements_since_owner(conversation).order(id: :desc).limit(MAX_CONSECUTIVE).pluck(:provider)
      last.size == MAX_CONSECUTIVE && last.uniq.size == 1 ? last.first : nil
    end

    def schedule_next
      LOCK.synchronize do
        return unless @generation.nil? || GENERATION[conversation.id] == @generation
      end
      self.class.start_later(conversation, forced: @forced, broadcaster: broadcaster)
    end

    # Nobody spoke: CLI errors are shown once as a note so they are not silent.
    def report_errors(contenders)
      contenders.select { |c| c.outcome == :error }.each do |c|
        note_once("#{c.participant.label} could not take part: #{c.error.to_s.truncate(300)}")
      end
    end

    def interrupt(pid)
      Process.kill("INT", -pid) # the CLI process group (Cli::Base)
      Thread.new do
        sleep STOP_GRACE
        begin
          Process.kill("TERM", -pid) if @lock.synchronize { @pids.value?(pid) }
        rescue Errno::ESRCH, Errno::EPERM
          nil
        end
      end
    rescue Errno::ESRCH, Errno::EPERM
      nil
    end
  end
end
