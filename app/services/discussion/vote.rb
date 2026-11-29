module Discussion
  # /vote (SPEC 010 G3): every participant proposes a solution (A, B, C… in the order they
  # finish), then every participant votes with "VOTE: <letter> — reason"; the result card
  # shows the tally, the winner or a tie (decided by the owner), and every ballot.
  # Runs in the channel's race slot, so Stop or an owner message cancels it.
  class Vote
    PHASE_TIMEOUT = 180 # s per phase (decision 7)
    CANCELLED_NOTE = "Vote cancelled."

    attr_reader :conversation, :broadcaster

    def initialize(conversation, question:, broadcaster: Turbo::StreamsChannel, timeout: PHASE_TIMEOUT)
      @conversation = conversation
      @question = question
      @broadcaster = broadcaster
      @timeout = timeout
      @lock = Mutex.new
      @pids = {}
      @cancelled = false
      @done = Queue.new
      @letters = ("A".."Z").to_a
    end

    def run
      Race.register_runner(conversation.id, self)
      participants = conversation.participants.unmuted.select { |p| CliProvider.find_by(key: p.provider_key)&.enabled? }
      proposals = propose(participants)
      return note(CANCELLED_NOTE) if cancelled?
      return note("Not enough proposals for a vote (#{proposals.size}).") if proposals.size < 2

      ballots = vote(participants, proposals)
      return note(CANCELLED_NOTE) if cancelled?
      result(proposals, ballots)
    ensure
      conversation.update!(phase: "discussing", phase_message_id: nil, phase_arg: nil) if conversation.phase == "voting"
      conversation.participants.each { |p| p.update!(state: "idle") unless p.state == "error" }
      Broadcasts.participants(conversation, broadcaster)
      Race.unregister_runner(conversation.id, self)
      @done << true
      Broadcasts.status(conversation, broadcaster)
    end

    # --- runner interface (Race registry, Ask) ---

    def spawned(ask, pid)
      stop_now = @lock.synchronize { @pids[ask] = pid; @cancelled }
      Race.interrupt_group(pid) if stop_now
    end

    def finished(ask) = @lock.synchronize { @pids.delete(ask) }

    def cancelled? = @lock.synchronize { @cancelled }

    def cancel!(_note = nil)
      pids = @lock.synchronize { @cancelled = true; @pids.values }
      pids.each { |pid| Race.interrupt_group(pid) }
    end

    def wait(seconds) = @done.pop(timeout: seconds)

    private

    def propose(participants)
      upto = conversation.messages.maximum(:id)
      @phase_proposals = true
      @proposals_in_order = []
      run_phase(participants) { |p| Ask.new(self, p, instruction: Prompt.propose_instruction(@question), upto: upto) }
      @proposals_in_order
    end

    # Runs one Ask per participant in parallel; proposals are posted as they finish.
    def run_phase(participants)
      asks = participants.map { |p| yield(p) }
      threads = asks.map do |ask|
        set_state(ask.participant, "thinking")
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            ask.run
            on_answer(ask)
          end
        end
      end
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + @timeout
      threads.each { |t| t.join([deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC), 0].max) }
      late = @lock.synchronize { @pids.dup }
      late.each_value { |pid| Race.interrupt_group(pid) }
      threads.each { |t| t.join(10) }
      late.each_key { |ask| ask.timed_out!(@timeout) }
      asks
    end

    def on_answer(ask)
      return set_state(ask.participant, ask.ok? ? "idle" : "error") unless @phase_proposals
      if ask.ok? && !cancelled?
        @lock.synchronize do
          letter = @letters[@proposals_in_order.size]
          msg = conversation.messages.create!(role: "assistant", kind: "proposal", author: letter, content: ask.text,
                                              provider: ask.participant.provider_key, model: ask.participant.effective_model)
          writer = MessageWriter.new(msg, broadcaster: broadcaster)
          ask.events.each { |e| writer.handle(e) }
          @proposals_in_order << msg
          broadcaster.broadcast_append_to(conversation, target: "messages", partial: "messages/message",
                                                        locals: { message: msg })
        end
      end
      set_state(ask.participant, ask.ok? ? "idle" : "error")
    end

    def vote(participants, proposals)
      upto = conversation.messages.maximum(:id)
      @phase_proposals = false
      asks = run_phase(participants) do |p|
        own = proposals.find { |m| m.provider == p.provider_key }&.author
        Ask.new(self, p, instruction: Prompt.ballot_instruction(proposals, own), upto: upto)
      end
      asks.map do |ask|
        own = proposals.find { |m| m.provider == ask.participant.provider_key }&.author
        [ask.participant, *parse_ballot(ask, proposals, own)]
      end
    end

    # => [letter or nil, reason]
    def parse_ballot(ask, proposals, own)
      return [nil, "no answer (#{ask.error.to_s.truncate(120)})"] unless ask.ok?
      line = ask.text.lines.map(&:strip).find { |l| l.match?(Prompt::BALLOT_FORMAT) }
      return [nil, "no valid ballot: #{ask.text.squish.truncate(120)}"] unless line
      m = line.match(Prompt::BALLOT_FORMAT)
      letter = m[1].upcase
      reason = m[2].to_s.sub(/\A[\s—–:-]+/, "").strip
      return [nil, "abstained (voted for its own proposal #{letter})"] if letter == own
      return [nil, "abstained (no proposal #{letter})"] unless proposals.any? { |p| p.author == letter }
      [letter, reason]
    end

    def result(proposals, ballots)
      tally = proposals.to_h { |p| [p.author, 0] }
      ballots.each { |_p, letter, _r| tally[letter] += 1 if letter }
      top = tally.values.max
      leaders = tally.select { |_l, n| n == top && n.positive? }.keys
      rows = proposals.map { |p| "| #{p.author} | #{CliProvider.label(p.provider, p.model)} | #{tally[p.author]} |" }
      verdict =
        if leaders.size == 1
          winner = proposals.find { |p| p.author == leaders.first }
          "**Winner: Proposal #{winner.author}** (#{CliProvider.label(winner.provider, winner.model)}, ##{winner.id})"
        elsif leaders.empty?
          "**No valid votes** — your call."
        else
          "**Tie between #{leaders.join(' and ')}** — your call."
        end
      lines = ballots.map do |participant, letter, reason|
        "- #{participant.label} → #{letter ? "**#{letter}** — #{reason}" : reason}"
      end
      content = [("**Question:** #{@question}" if @question.present?),
                 "| Proposal | Author | Votes |\n|---|---|---|\n#{rows.join("\n")}", verdict,
                 "**Ballots**\n\n#{lines.join("\n")}"].compact.join("\n\n")
      msg = conversation.messages.create!(role: "assistant", kind: "vote_result", content: content)
      broadcaster.broadcast_append_to(conversation, target: "messages", partial: "messages/message",
                                                    locals: { message: msg })
    end

    def note(text)
      msg = conversation.messages.create!(role: "system", content: text)
      broadcaster.broadcast_append_to(conversation, target: "messages", partial: "messages/message",
                                                    locals: { message: msg })
    end

    def set_state(participant, state)
      participant.update!(state: state)
      Broadcasts.participants(conversation, broadcaster)
    end
  end
end
