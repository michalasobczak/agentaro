module Discussion
  # What a participant receives (SPEC 009 section 5, SPEC 001 naturalness principle, SPEC 010).
  module Prompt
    DRAFT_NOTE = "Note: your previous draft was not posted — another participant spoke first."
    HIDDEN_NOTE = "Note: the owner muted you for part of the discussion; messages from that time are not shown to you."
    HEADER = "New in the discussion since you last spoke or read (author and message number in brackets):"
    DECIDE = "Decide now: if you have something worth adding, write your message (no preamble such as " \
             "\"I'll check…\"). If you have nothing to add, answer exactly PASS."
    ANALYSIS = <<~TEXT.freeze
      Cross-analysis of the discussion below. Write in Markdown with three sections:
      **Agreement**, **Contradictions**, **Open points**. Every point references the statements it is
      based on by number, e.g. (#12, #15). Be concise; do not take sides unless the evidence is clear.
    TEXT

    # SPEC 010
    CONCLUDE = "The owner asked to wrap up the discussion. Give your final position in 1-2 sentences, " \
               "no new topics. If you have nothing to add to what was said, answer exactly PASS."
    CONCLUSION = <<~TEXT.freeze
      The owner asked to conclude the discussion below. Write the **Conclusion** in Markdown:
      **Decision** (what the discussion settles on, one or two sentences), **Why** (the main reasons),
      **Still open** (what remains unresolved). Reference statements by number, e.g. (#12). Be concise.
    TEXT
    PROPOSE = "The owner called a vote. Propose your solution in one short paragraph: what you recommend " \
              "and the main reason. Do not answer PASS; do not discuss other proposals yet."
    BALLOT_FORMAT = /^\W*VOTE\W*:?\W*([A-Z])\b\W*(.*)$/i

    module_function

    def label(message)
      message.role == "user" ? "Owner" : message.author_label
    end

    def transcript(messages)
      messages.map { |m| "[##{m.id} #{label(m)}]\n#{m.content}" }.join("\n\n")
    end

    # Thread messages participants read: owner messages and statements with content, proposals,
    # conclusions and vote results - without analyses, commands, notes or pending messages.
    def readable(conversation)
      conversation.messages.where(role: %w[user assistant], status: %w[ok error], kind: [nil, *Message::DISCUSSION_KINDS])
                  .where.not(content: [nil, ""])
    end

    def for_participant(conversation, session, upto:, instruction: DECIDE)
      seen = session&.last_seen_message_id || 0
      fresh = readable(conversation).where("id > ? AND id <= ?", seen, upto).order(:id).to_a
      # Fresh from the database: the mute state may have changed since the channel was loaded.
      participant = Participant.find_by(conversation_id: conversation.id, provider_key: session&.provider_key)
      hidden = participant ? fresh.select { |m| participant.hidden?(m.id) } : []
      fresh -= hidden
      parts = []
      parts << DRAFT_NOTE if session&.draft_discarded?
      parts << HIDDEN_NOTE if hidden.any?
      parts << "#{HEADER}\n\n#{transcript(fresh)}" if fresh.any?
      parts << instruction
      parts.join("\n\n---\n\n")
    end

    # cli: false = what sessions got before SPEC 013 (project instructions and channel rules only).
    def system_prompt(conversation, participant, cli: true)
      others = conversation.participants.reject { |p| p.id == participant.id }
                           .map { |p| "#{p.label} (@#{p.handle})" }
      instructions = <<~TEXT
        You are #{participant.label}, one participant in a group discussion in a chat channel.
        The other participants: Owner (the human who runs the channel)#{others.any? ? ", #{others.join(', ')}" : ''}.
        Messages are labelled with their number and author, e.g. [#12 Owner].
        Talk naturally as yourself: be brief and specific (usually 1-5 sentences), reply to others by
        name when relevant, agree or disagree with reasons, ask questions. Do not repeat what was said
        and do not summarise the thread unless asked. Never start with a preamble such as "I'll check…".
        Use tools only when they really help, and keep it quick.
        If you have nothing worth adding right now, answer exactly PASS and nothing else.
      TEXT
      Instructions.build(conversation.project, participant.provider_key, rules: instructions, cli: cli)
    end

    def conclude_instruction(focus)
      focus.present? ? "#{CONCLUDE}\nThe owner's focus: #{focus}" : CONCLUDE
    end

    def propose_instruction(question)
      topic = question.presence || "the topic under discussion."
      "#{PROPOSE}\nThe question: #{topic}"
    end

    def ballot_instruction(proposals, own_letter)
      list = proposals.map { |m| "Proposal #{m.author} (#{CliProvider.label(m.provider, m.model)}):\n#{m.content}" }
      own = own_letter ? " You may not vote for your own proposal (#{own_letter})." : ""
      "Vote on the proposals below.#{own} Answer with exactly one line:\n" \
        "VOTE: <letter> — <one-sentence reason>\n\n#{list.join("\n\n")}"
    end

    # The whole thread as seen by `provider_key` (messages hidden from a muted CLI are left out).
    def visible_to(conversation, provider_key)
      participant = Participant.find_by(conversation_id: conversation.id, provider_key: provider_key)
      messages = readable(conversation).order(:id).to_a
      participant ? messages.reject { |m| participant.hidden?(m.id) } : messages
    end

    def conclusion(conversation, focus, provider_key: nil)
      focus_line = focus.present? ? "Owner's focus: #{focus}\n" : ""
      "#{CONCLUSION}#{focus_line}\nDiscussion:\n\n#{transcript(visible_to(conversation, provider_key))}"
    end

    def analysis(conversation, provider_key: nil)
      "#{ANALYSIS}\nDiscussion:\n\n#{transcript(visible_to(conversation, provider_key))}"
    end
  end
end
