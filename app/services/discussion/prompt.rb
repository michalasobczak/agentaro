module Discussion
  # What a participant receives (SPEC 009 section 5, SPEC 001 naturalness principle).
  module Prompt
    DRAFT_NOTE = "Note: your previous draft was not posted — another participant spoke first."
    HEADER = "New in the discussion since you last spoke or read (author and message number in brackets):"
    DECIDE = "Decide now: if you have something worth adding, write your message (no preamble such as " \
             "\"I'll check…\"). If you have nothing to add, answer exactly PASS."
    ANALYSIS = <<~TEXT.freeze
      Cross-analysis of the discussion below. Write in Markdown with three sections:
      **Agreement**, **Contradictions**, **Open points**. Every point references the statements it is
      based on by number, e.g. (#12, #15). Be concise; do not take sides unless the evidence is clear.
    TEXT

    module_function

    def label(message)
      message.role == "user" ? "Owner" : message.author_label
    end

    def transcript(messages)
      messages.map { |m| "[##{m.id} #{label(m)}]\n#{m.content}" }.join("\n\n")
    end

    # Thread messages a participant should read: user and assistant statements with content,
    # without analyses, notes or pending messages.
    def readable(conversation)
      conversation.messages.where(role: %w[user assistant], status: %w[ok error], kind: nil)
                  .where.not(content: [nil, ""])
    end

    def for_participant(conversation, session, upto:)
      seen = session&.last_seen_message_id || 0
      fresh = readable(conversation).where("id > ? AND id <= ?", seen, upto).order(:id).to_a
      parts = []
      parts << DRAFT_NOTE if session&.draft_discarded?
      parts << "#{HEADER}\n\n#{transcript(fresh)}" if fresh.any?
      parts << DECIDE
      parts.join("\n\n---\n\n")
    end

    def system_prompt(conversation, participant)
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
      [conversation.project.shared_instructions.presence, instructions].compact.join("\n\n")
    end

    def analysis(conversation)
      "#{ANALYSIS}\nDiscussion:\n\n#{transcript(readable(conversation).where(role: %w[user assistant]).order(:id).to_a)}"
    end
  end
end
