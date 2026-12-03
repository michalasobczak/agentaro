module Discussion
  # The thread for a card written over the whole discussion (Analyze, the Conclusion of /conclude).
  # A short thread goes verbatim. A long one (SPEC 016 G12: Analyze broke down on a very
  # long history) goes as the Summary tree for the older part,
  # coarsest entries first, plus the latest statements verbatim, so the prompt stops growing with
  # the channel. Summaries carry their statement ranges, so the card can still cite them.
  module History
    FULL_LIMIT = 100_000   # characters of transcript sent verbatim as a whole
    TAIL_BUDGET = 60_000   # characters of the latest statements kept verbatim in a long thread
    GAP_LIMIT = 30_000     # characters for older statements no summary covers (most recent kept)
    GAP_EXCERPT = 240      # characters per such statement

    module_function

    def for_card(conversation, provider_key: nil, full_limit: FULL_LIMIT, tail_budget: TAIL_BUDGET)
      messages = Prompt.visible_to(conversation, provider_key)
      full = Prompt.transcript(messages)
      return "Discussion:\n\n#{full}" if full.length <= full_limit

      tail = latest(messages, tail_budget)
      older = messages.take(messages.size - tail.size)
      <<~TEXT
        The discussion is long (#{messages.size} statements, ##{messages.first.id}–##{messages.last.id}). Its older part is given as
        summaries with the statements they cover in brackets; cite such a range, e.g. (#904–#923),
        when a point rests on it. The latest statements follow verbatim.

        Earlier discussion (summaries, oldest first):

        #{outline(conversation, older)}

        Latest statements (verbatim):

        #{Prompt.transcript(tail)}
      TEXT
    end

    # The latest statements that fit in TAIL_BUDGET (at least one).
    def latest(messages, budget = TAIL_BUDGET)
      size = 0
      tail = []
      messages.reverse_each do |m|
        cost = m.content.to_s.length + 40
        break if tail.any? && size + cost > budget
        tail.unshift(m)
        size += cost
      end
      tail
    end

    # Summary entries covering `older`, coarsest first: an entry that ends before the cut is used
    # whole; one that runs past it is replaced by its entries. Statements no entry covers (the
    # summary is missing or behind) are given as short excerpts.
    def outline(conversation, older)
      return "(none)" if older.empty?
      cut = older.last.id
      entries = SummaryParagraph.where(conversation_id: conversation.id).to_a
      kids = entries.group_by(&:parent_id)
      chosen = []
      pick = lambda do |list|
        list.sort_by { |e| [e.first_message_id, e.id] }.each do |e|
          next if e.first_message_id > cut
          if e.last_message_id <= cut || kids[e.id].blank? then chosen << e
          else pick.call(kids[e.id])
          end
        end
      end
      pick.call(kids[nil] || [])

      covered = chosen.map { |e| e.first_message_id..e.last_message_id }
      gaps = older.reject { |m| covered.any? { |r| r.cover?(m.id) } }
      lines = chosen.map { |e| [e.first_message_id, entry_line(e)] }
      lines += gap_lines(gaps)
      lines.sort_by(&:first).map(&:last).join("\n\n")
    end

    def entry_line(entry)
      range = entry.first_message_id == entry.last_message_id ? "##{entry.first_message_id}" : "##{entry.first_message_id}–##{entry.last_message_id}"
      when_ = entry.started_at ? " #{I18n.l(entry.started_at.in_time_zone, format: '%a %-d %b %H:%M')}" : ""
      "[#{range},#{when_}, #{SummaryParagraph::LABELS[entry.level].downcase}] #{entry.content.squish}"
    end

    def gap_lines(gaps)
      kept = []
      size = 0
      gaps.reverse_each do |m|
        line = "[##{m.id} #{Prompt.label(m)}, excerpt] #{m.content.to_s.squish.truncate(GAP_EXCERPT)}"
        break if size + line.length > GAP_LIMIT
        kept.unshift([m.id, line])
        size += line.length
      end
      omitted = gaps.size - kept.size
      omitted.positive? ? [[gaps.first.id, "[##{gaps.first.id}–##{gaps[omitted - 1].id}: #{omitted} older statements omitted, not summarized]"]] + kept : kept
    end
  end
end
