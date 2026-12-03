require "open3"
require "json"
require "timeout"

# SPEC 016: the Summary tab of a channel — paragraphs, each covering a few minutes of the
# discussion. A paragraph is written by Claude (Haiku) once the oldest unsummarized message is
# `delay` old, so there is enough material; earlier paragraphs are never rewritten.
module Summaries
  BATCH = 20 # messages per paragraph when catching up on an older channel

  module_function

  def model = ENV.fetch("AGENTARO_SUMMARY_MODEL", "haiku")
  def delay = ENV.fetch("AGENTARO_SUMMARY_DELAY", "180").to_i.seconds

  # Off in tests unless a test turns it on: it would start a real CLI in the background.
  def enabled? = Rails.configuration.x.summaries_enabled != false

  def unsummarized(conversation)
    after = conversation.summary_paragraphs.maximum(:last_message_id) || 0
    conversation.messages.where("messages.id > ?", after).where(status: "ok", role: %w[user assistant])
                .where("kind IS NULL OR kind != ?", "command").where.not(content: [nil, ""])
  end

  # When the next paragraph is due: `delay` after the oldest message it will cover.
  def due_at(conversation)
    oldest = unsummarized(conversation).minimum(:created_at)
    oldest && oldest + delay
  end

  # Schedules the next paragraph of a channel, unless one is already scheduled or running
  # (that one requests again when it is done, so newer messages are never forgotten).
  # `retry_after`: after a failed call, wait at least that long (no loop of failing calls).
  def request(conversation, retry_after: nil)
    return unless enabled? && conversation&.channel? && (due = due_at(conversation))
    due = [due, Time.current + retry_after].max if retry_after
    id = conversation.id
    claimed = AgentaroRuntime::SUMMARIES_LOCK.synchronize do
      next false if AgentaroRuntime::SUMMARIES[id]
      AgentaroRuntime::SUMMARIES[id] = :scheduled
    end
    return unless claimed
    SummaryJob.set(wait: [due - Time.current, 0].max).perform_later(id)
  end

  def run(id, summarizer: Summarizer.new, broadcaster: Turbo::StreamsChannel)
    conversation = Conversation.find_by(id: id)
    ok = conversation ? Runner.new(conversation, summarizer: summarizer, broadcaster: broadcaster).call : true
  ensure
    AgentaroRuntime::SUMMARIES_LOCK.synchronize { AgentaroRuntime::SUMMARIES.delete(id) }
    request(conversation, retry_after: (delay unless ok)) if conversation
  end

  # The panel is the pins panel with a Summary tab; it is replaced as a whole.
  def broadcast(conversation, broadcaster = Turbo::StreamsChannel)
    fresh = Conversation.find(conversation.id)
    broadcaster.broadcast_replace_to(fresh, target: "pins-panel", partial: "pins/panel", locals: { conversation: fresh })
  end

  # Writes the paragraphs for every unsummarized message (one per BATCH messages).
  class Runner
    def initialize(conversation, summarizer: Summarizer.new, broadcaster: Turbo::StreamsChannel)
      @conversation = conversation
      @summarizer = summarizer
      @broadcaster = broadcaster
    end

    def call
      Summaries.unsummarized(@conversation).to_a.each_slice(BATCH) do |batch|
        previous = @conversation.summary_paragraphs.ordered.last&.content
        text = @summarizer.call(batch, previous: previous)
        @conversation.summary_paragraphs.create!(content: text, first_message_id: batch.first.id,
                                                 last_message_id: batch.last.id)
        Summaries.broadcast(@conversation, @broadcaster)
      end
      true
    rescue StandardError => e
      # Left for the next request; the panel shows how many messages wait.
      Rails.logger.warn("[summaries #{@conversation.id}] #{e.class}: #{e.message}")
      false
    end
  end

  # Calls Claude Code once for a part of the discussion; returns 1-3 sentences of Markdown.
  class Summarizer
    class Error < StandardError; end

    PROMPT = <<~TEXT.freeze
      Below is the next part of a discussion between the owner ("You") and AI coding assistants.
      Tell this part as a very short story of how the discussion moved on: what it was about,
      where it went, what got settled or stayed open. 1 to 3 sentences, no more.
      Summarize the part as a whole: do NOT go message by message or participant by participant,
      and do not report who said what; name a participant only when it changed the course.
      Be faithful and add no opinion of your own. No heading, no list, no preamble. Write in the
      language most of these messages are written in, whatever other instructions say about
      language. Reply with the story only.
    TEXT
    CONTENT_MAX = 4000
    LENGTH_MAX = 800

    def initialize(command: nil, model: Summaries.model, timeout: 180)
      @command = command || CliProvider.find_by(key: "claude_code")&.command || "claude"
      @model = model
      @timeout = timeout
    end

    def call(messages, previous: nil)
      parse(run(prompt(messages, previous: previous)))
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
