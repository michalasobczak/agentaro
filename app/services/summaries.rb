require "open3"
require "json"
require "timeout"

# SPEC 016: one-sentence summaries of a channel's messages for the Summary tab.
# After a statement, one background call to Claude (Haiku) summarizes every message that has
# none yet. One summarizer runs per channel; a request while it runs makes it go once more.
module Summaries
  OWN_MAX = 120 # an owner's message this short is its own summary (no model call)
  BATCH = 30    # messages per CLI call
  MAX_LENGTH = 200

  module_function

  def model = ENV.fetch("AGENTARO_SUMMARY_MODEL", "haiku")

  # Off in tests unless a test turns it on: it would start a real CLI in the background.
  def enabled? = Rails.configuration.x.summaries_enabled != false

  def unsummarized(conversation)
    conversation.messages.where(summary: nil, status: "ok", role: %w[user assistant])
                .where("kind IS NULL OR kind != ?", "command").where.not(content: [nil, ""])
  end

  # Starts the summarizer for a channel in the background, if there is anything to do.
  def request(conversation, broadcaster: Turbo::StreamsChannel)
    return unless enabled? && conversation&.channel? && unsummarized(conversation).exists?
    id = conversation.id
    start = AgentaroRuntime::SUMMARIES_LOCK.synchronize do
      if AgentaroRuntime::SUMMARIES[id]
        AgentaroRuntime::SUMMARIES[id] = :again
        false
      else
        AgentaroRuntime::SUMMARIES[id] = :running
      end
    end
    return unless start
    AgentaroRuntime.detach("summaries-#{id}") { run_until_done(id, broadcaster) }
  end

  def run_until_done(id, broadcaster)
    loop do
      conversation = Conversation.find_by(id: id)
      Runner.new(conversation, broadcaster: broadcaster).call if conversation
      again = AgentaroRuntime::SUMMARIES_LOCK.synchronize do
        next true if AgentaroRuntime::SUMMARIES[id] == :again && (AgentaroRuntime::SUMMARIES[id] = :running)
        AgentaroRuntime::SUMMARIES.delete(id)
        false
      end
      break unless again
    end
  rescue Exception # rubocop:disable Lint/RescueException - free the channel, then let detach log it
    AgentaroRuntime::SUMMARIES_LOCK.synchronize { AgentaroRuntime::SUMMARIES.delete(id) }
    raise
  end

  # The panel is the pins panel with a Summary tab; it is replaced as a whole.
  def broadcast(conversation, broadcaster = Turbo::StreamsChannel)
    fresh = Conversation.find(conversation.id)
    broadcaster.broadcast_replace_to(fresh, target: "pins-panel", partial: "pins/panel", locals: { conversation: fresh })
  end

  # One pass over a channel's unsummarized messages.
  class Runner
    def initialize(conversation, summarizer: Summarizer.new, broadcaster: Turbo::StreamsChannel)
      @conversation = conversation
      @summarizer = summarizer
      @broadcaster = broadcaster
    end

    def call
      todo = Summaries.unsummarized(@conversation).to_a
      return if todo.empty?
      own, rest = todo.partition { |m| m.role == "user" && m.content.squish.length <= OWN_MAX }
      # update_columns: a summary is not activity, the conversation keeps its place in the sidebar.
      own.each { |m| m.update_columns(summary: m.content.squish) }
      Summaries.broadcast(@conversation, @broadcaster) if own.any?
      rest.each_slice(BATCH) do |batch|
        found = begin
          @summarizer.call(batch)
        rescue StandardError => e
          Rails.logger.warn("[summaries #{@conversation.id}] #{e.class}: #{e.message}")
          {}
        end
        saved = batch.count do |m|
          text = found[m.id].to_s.squish
          text.present? && m.update_columns(summary: text.truncate(MAX_LENGTH))
        end
        Summaries.broadcast(@conversation, @broadcaster) if saved.positive?
      end
    end
  end

  # Calls Claude Code once for a batch of messages; returns { message_id => sentence }.
  class Summarizer
    class Error < StandardError; end

    PROMPT = <<~TEXT.freeze
      Below are messages from a discussion. Summarize EACH message in ONE short sentence
      (at most 15 words) that says what its author said, chose or proposed. Be faithful and add
      no judgement. Start with a verb, without naming or describing the author
      (for example "Prefers two spaces, as RuboCop does."). Write each sentence in the language
      the message itself is written in, whatever other instructions say about language.
      Reply ONLY with a JSON object that maps each message id to its sentence, like {"12": "..."}.
    TEXT
    CONTENT_MAX = 4000

    def initialize(command: nil, model: Summaries.model, timeout: 120)
      @command = command || CliProvider.find_by(key: "claude_code")&.command || "claude"
      @model = model
      @timeout = timeout
    end

    def call(messages)
      parse(run(prompt(messages)))
    end

    def prompt(messages)
      items = messages.map do |m|
        body = m.content.to_s.truncate(CONTENT_MAX).gsub(%r{</?message[^>]*>}i, "")
        %(<message id="#{m.id}" author="#{m.author_label.delete('"')}">\n#{body}\n</message>)
      end
      "#{PROMPT}\n#{items.join("\n\n")}\n"
    end

    # The CLI's `--output-format json` result; the answer is in "result".
    def parse(output)
      data = JSON.parse(output.to_s)
      raise Error, data["result"].to_s.truncate(200) if data["is_error"]
      json = data["result"].to_s[/\{.*\}/m] or raise Error, "no JSON object in the answer"
      JSON.parse(json).each_with_object({}) { |(k, v), h| h[k.to_i] = v.to_s if k.to_s =~ /\A\d+\z/ }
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
