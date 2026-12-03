require "open3"
require "json"
require "timeout"

# SPEC 016: the Summary tab of a channel — a tree of short stories.
# - Parts (level 0) tell a few minutes of the discussion. A part is written by Claude (Haiku) once
#   the oldest unsummarized message is `delay` old, so there is enough material. A part never
#   crosses a full hour.
# - When the channel spans more than an hour / 4 hours / a day, every closed hour / 4-hour block /
#   day with at least two entries not yet folded gets a summary of its own, written from those
#   entries, which are folded under it (collapsed in the panel). Written entries never change.
module Summaries
  BATCH = 20 # messages per part when catching up on an older channel
  LEVELS = [SummaryParagraph::HOUR, SummaryParagraph::FOUR_HOURS, SummaryParagraph::DAY].freeze

  module_function

  def model = ENV.fetch("AGENTARO_SUMMARY_MODEL", "haiku")
  def delay = ENV.fetch("AGENTARO_SUMMARY_DELAY", "180").to_i.seconds

  # Off in tests unless a test turns it on: it would start a real CLI in the background.
  def enabled? = Rails.configuration.x.summaries_enabled != false

  def unsummarized(conversation)
    after = SummaryParagraph.where(conversation_id: conversation.id).maximum(:last_message_id) || 0
    conversation.messages.where("messages.id > ?", after).where(status: "ok", role: %w[user assistant])
                .where("kind IS NULL OR kind != ?", "command").where.not(content: [nil, ""])
  end

  # When the next part is due: `delay` after the oldest message it will cover.
  def due_at(conversation)
    oldest = unsummarized(conversation).minimum(:created_at)
    oldest && oldest + delay
  end

  # Windows that can get a summary of their own: [level, window start, unfolded entries], for a
  # channel spanning more than the level, with at least two entries in the window. Only those
  # with `closed_by` past their end are returned when it is given.
  def foldable(conversation, closed_by: nil)
    entries = SummaryParagraph.where(conversation_id: conversation.id).to_a # fresh, not a cached association
    return [] if entries.empty?
    first = conversation.messages.minimum(:created_at)
    last = conversation.messages.maximum(:created_at)
    LEVELS.flat_map do |level|
      next [] unless last - first > SummaryParagraph::SIZES[level]
      entries.select { |e| e.parent_id.nil? && e.level < level }
             .group_by { |e| SummaryParagraph.window_start(level, e.started_at) }
             .select { |start, kids| kids.size >= 2 && (!closed_by || SummaryParagraph.window_end(level, start) <= closed_by) }
             .map { |start, kids| [level, start, kids.sort_by(&:started_at)] }
    end
  end

  # When the next fold is due: the end of the earliest window that can be folded.
  def fold_due_at(conversation)
    foldable(conversation).map { |level, start, _| SummaryParagraph.window_end(level, start) }.min
  end

  # Schedules the next pass for a channel at the earliest due time. A pass already running asks
  # again when it is done; one scheduled later is replaced by an earlier one.
  # `retry_after`: after a failed call, wait at least that long (no loop of failing calls).
  def request(conversation, retry_after: nil)
    return unless enabled? && conversation&.channel?
    due = [due_at(conversation), fold_due_at(conversation)].compact.min or return
    due = [due, Time.current + retry_after].max if retry_after
    id = conversation.id
    claimed = AgentaroRuntime::SUMMARIES_LOCK.synchronize do
      state = AgentaroRuntime::SUMMARIES[id]
      next false if state && (state[:running] || state[:at] <= due)
      AgentaroRuntime::SUMMARIES[id] = { at: due, running: false }
    end
    return unless claimed
    SummaryJob.set(wait: [due - Time.current, 0].max).perform_later(id, due.to_f)
  end

  # `at`: the due time the job was scheduled for; a job replaced by an earlier one does nothing.
  def run(id, at: nil, summarizer: Summarizer.new, broadcaster: Turbo::StreamsChannel)
    mine = AgentaroRuntime::SUMMARIES_LOCK.synchronize do
      state = AgentaroRuntime::SUMMARIES[id]
      next false if state && (state[:running] || (at && (state[:at].to_f - at).abs > 0.001))
      AgentaroRuntime::SUMMARIES[id] = { at: Time.current, running: true }
    end
    return unless mine
    begin
      conversation = Conversation.find_by(id: id)
      ok = conversation ? Runner.new(conversation, summarizer: summarizer, broadcaster: broadcaster).call : true
    ensure
      AgentaroRuntime::SUMMARIES_LOCK.synchronize { AgentaroRuntime::SUMMARIES.delete(id) }
      request(conversation, retry_after: (delay unless ok)) if conversation
    end
  end

  # The panel is the pins panel with a Summary tab; it is replaced as a whole.
  def broadcast(conversation, broadcaster = Turbo::StreamsChannel)
    fresh = Conversation.find(conversation.id)
    broadcaster.broadcast_replace_to(fresh, target: "pins-panel", partial: "pins/panel", locals: { conversation: fresh })
  end

  # One pass: parts for every unsummarized message, then every closed window that can be folded.
  class Runner
    def initialize(conversation, summarizer: Summarizer.new, broadcaster: Turbo::StreamsChannel)
      @conversation = conversation
      @summarizer = summarizer
      @broadcaster = broadcaster
    end

    def call
      write_parts
      fold
      true
    rescue StandardError => e
      # Left for the next request; the panel shows how many messages wait.
      Rails.logger.warn("[summaries #{@conversation.id}] #{e.class}: #{e.message}")
      false
    end

    private

    # A part never crosses a full hour, so it folds into exactly one hour, block and day.
    def write_parts
      todo = Summaries.unsummarized(@conversation).to_a
      hours = todo.chunk_while { |a, b| a.created_at.in_time_zone.beginning_of_hour == b.created_at.in_time_zone.beginning_of_hour }
      hours.flat_map { |hour| hour.each_slice(BATCH).to_a }.each do |batch|
        previous = SummaryParagraph.where(conversation_id: @conversation.id).parts.ordered.last&.content
        text = @summarizer.call(batch, previous: previous)
        @conversation.summary_paragraphs.create!(level: SummaryParagraph::PART, content: text,
                                                 first_message_id: batch.first.id, last_message_id: batch.last.id,
                                                 started_at: batch.first.created_at, ended_at: batch.last.created_at)
        Summaries.broadcast(@conversation, @broadcaster)
      end
    end

    # Lower levels first: an hour's summary can then be folded into its 4-hour block and day.
    def fold
      Summaries::LEVELS.each do |level|
        Summaries.foldable(@conversation, closed_by: Time.current).select { |l, _, _| l == level }.each do |_, start, kids|
          label = SummaryParagraph.window_label(level, start)
          text = @summarizer.fold(kids.map(&:content), label: label)
          SummaryParagraph.transaction do
            parent = @conversation.summary_paragraphs.create!(
              level: level, content: text, first_message_id: kids.map(&:first_message_id).min,
              last_message_id: kids.map(&:last_message_id).max, started_at: kids.first.started_at,
              ended_at: kids.map(&:ended_at).compact.max
            )
            SummaryParagraph.where(id: kids.map(&:id)).update_all(parent_id: parent.id)
          end
          Summaries.broadcast(@conversation, @broadcaster)
        end
      end
    end
  end

  # Calls Claude Code once for a part (or a fold) of the discussion; returns 1-3 sentences of Markdown.
  class Summarizer
    class Error < StandardError; end

    PROMPT = <<~TEXT.freeze
      Below is the next part of a discussion between the owner ("You") and AI coding assistants.
      Tell this part as a very short story of how the discussion moved on: what it was about,
      where it went, what got settled or stayed open. 1 to 3 sentences, no more.
      Summarize the part as a whole: do NOT go message by message or participant by participant,
      and do not report who said what; name a participant only when it changed the course.
      Be faithful and add no opinion of your own. No heading, no list, no preamble.
    TEXT
    CONTENT_MAX = 4000
    LENGTH_MAX = 800

    def initialize(command: nil, model: Summaries.model, timeout: 180)
      @command = command || CliProvider.find_by(key: "claude_code")&.command || "claude"
      @model = model
      @timeout = timeout
    end

    FOLD_PROMPT = <<~TEXT.freeze
      Below are short stories of consecutive parts of one discussion between the owner ("You")
      and AI coding assistants, all from %<label>s, oldest first. Tell this whole period as one
      very short story: what it was about, where it went, what got settled or stayed open.
      1 to 3 sentences, no more. Do not retell the parts one by one. Be faithful and add no
      opinion of your own. No heading, no list, no preamble.
    TEXT

    POLISH = "ąćęłńóśźżĄĆĘŁŃÓŚŹŻ"

    def call(messages, previous: nil)
      generate(prompt(messages, previous: previous), self.class.language(messages.map(&:content)))
    end

    # A summary of a closed hour, 4-hour block or day from its entries' stories.
    def fold(texts, label:)
      generate(fold_prompt(texts, label: label), self.class.language(texts))
    end

    # The discussion's language, decided here rather than left to the model: Haiku sometimes
    # answered a Polish discussion in English. "Polish", "English" or nil (unknown).
    def self.language(texts)
      letters = texts.join(" ").scan(/\p{L}/)
      return nil if letters.size < 20
      return "Polish" if letters.count { |c| POLISH.include?(c) }.fdiv(letters.size) > 0.004
      return "English" if letters.count(&:ascii_only?).fdiv(letters.size) > 0.995
      nil
    end

    def self.in_language?(text, language)
      case language
      when "Polish" then text.length < 60 || text.count(POLISH) >= 2
      when "English" then text.count(POLISH).zero?
      else true
      end
    end

    # The language goes last, after the material, where the model heeds it best. An answer in
    # another language is asked for once more; then the pass fails and is retried later.
    def generate(prompt, language)
      text = parse(run(prompt + final_line(language)))
      return text if self.class.in_language?(text, language)
      text = parse(run(prompt + final_line(language, again: true)))
      self.class.in_language?(text, language) ? text : raise(Error, "the answer is not in #{language}")
    end

    def final_line(language, again: false)
      where = language ? "in #{language}" : "in the language most of the material above is written in"
      line = "\nWrite the story #{where}, whatever other instructions say about language. Reply with the story only.\n"
      again ? "#{line}Your previous answer was not #{where}. Write it #{where}.\n" : line
    end

    def fold_prompt(texts, label:)
      parts = texts.each_with_index.map { |t, i| %(<part n="#{i + 1}">\n#{t.gsub(%r{</?part[^>]*>}i, "")}\n</part>) }
      "#{format(FOLD_PROMPT, label: label)}\n#{parts.join("\n\n")}\n"
    end

    def prompt(messages, previous: nil)
      items = messages.map do |m|
        body = m.content.to_s.truncate(CONTENT_MAX).gsub(%r{</?message[^>]*>}i, "")
        %(<message id="#{m.id}" author="#{self.class.author(m)}">\n#{body}\n</message>)
      end
      context = previous.present? ? "Summary of the part before (context only, do not repeat it):\n#{previous}\n\n" : ""
      "#{PROMPT}\n#{context}#{items.join("\n\n")}\n"
    end

    # "You", "Codex", "Claude Code (analysis)".
    def self.author(message)
      return "You" if message.role == "user"
      name = CliProvider.find_by(key: message.provider.presence || message.conversation.provider_key)&.name ||
             message.provider.to_s
      name = "#{name} (#{message.kind.tr('_', ' ')})" if message.kind.present?
      name.delete('"')
    end

    # The CLI's `--output-format json` result; the paragraph is in "result".
    def parse(output)
      data = JSON.parse(output.to_s)
      raise Error, data["result"].to_s.truncate(200) if data["is_error"]
      text = data["result"].to_s.strip.sub(/\A```\w*\n?/, "").sub(/\n?```\z/, "").strip
      raise Error, "empty answer" if text.empty?
      text.truncate(LENGTH_MAX)
    rescue JSON::ParserError => e
      raise Error, "unreadable answer: #{e.message}"
    end

    # An empty directory outside every project: no project CLAUDE.md or memory is read, and
    # nothing is written into a project. No tools, no saved session.
    def self.workdir
      Pathname(Dir.tmpdir).join("agentaro-summaries").tap(&:mkpath).to_s
    end

    private

    def run(prompt)
      argv = [@command, "-p", "--model", @model, "--tools", "", "--no-session-persistence", "--output-format", "json"]
      dir = self.class.workdir
      Open3.popen3({ "PWD" => dir }, *argv, chdir: dir, pgroup: true) do |stdin, stdout, stderr, wait|
        stdout.set_encoding(Encoding::UTF_8)
        stdin.write(prompt.encode(Encoding::UTF_8))
        stdin.close
        err = Thread.new { stderr.read }
        out = begin
          Timeout.timeout(@timeout) { stdout.read }
        rescue Timeout::Error
          Process.kill("TERM", -wait.pid) rescue nil
          raise Error, "timed out after #{@timeout}s"
        end
        status = wait.value
        raise Error, "exit #{status.exitstatus}: #{err.value.to_s.strip.truncate(200)}" unless status.success? || out.present?
        out
      end
    rescue Errno::ENOENT => e
      raise Error, "CLI not found: #{e.message}"
    end
  end
end
