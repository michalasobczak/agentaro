require "open3"
require "json"
require "timeout"

module Cli
  # OpenCode adapter (`opencode run --format json`), SPEC 006.
  # Event format confirmed against OpenCode 1.18.23 (test/fixtures/files/opencode_*.jsonl):
  # step_start, text (whole parts, no deltas), tool_use (already finished), step_finish, error.
  # The session id is assigned by OpenCode and reported in every event as "sessionID".
  class OpenCode < Base
    MODELS_TTL = 600 # s, cache for `opencode models`
    @models_cache = {}
    @models_lock = Mutex.new

    class << self
      # Full catalog from `opencode models` (may include models the account cannot use).
      def models(command)
        @models_lock.synchronize do
          cached = @models_cache[command]
          return cached[:list] if cached && cached[:at] > Time.now - MODELS_TTL
          list = fetch_models(command)
          @models_cache[command] = { list: list, at: Time.now } if list.any?
          list
        end
      end

      private

      def fetch_models(command)
        out, status = Timeout.timeout(20) { Open3.capture2(command, "models") }
        status.success? ? out.lines.map(&:strip).grep(%r{\A[\w.-]+/\S+\z}) : []
      rescue StandardError
        []
      end
    end

    def stream(prompt:, cwd:, session_id: nil, resume: false, model: nil, permission_mode: nil,
               system_prompt: nil, on_spawn: nil, &block)
      # Error logs on stderr: a provider error (e.g. a usage limit) appears only there, while
      # `opencode run` itself keeps waiting with no output (seen with OpenCode Go, 1.18.23).
      argv = [command, "run", "--format", "json", "--print-logs", "--log-level", "ERROR"]
      argv += ["-m", model] if model.present?
      argv += ["-s", session_id] if resume && session_id.present?
      argv << "--auto" if permission_mode == "bypassPermissions"
      # `opencode run` has no system prompt flag: project instructions open a new session.
      if system_prompt.present? && !resume
        prompt = "Project instructions:\n#{system_prompt}\n\n#{prompt}"
      end

      @session_reported = false
      run_process(argv, prompt: prompt, cwd: cwd, on_spawn: on_spawn) { |line| parse(line, &block) }
      yield Event.new(type: :done, status: "ok")
    end

    private

    # The main agent's model call failed (not the side call that writes the session title).
    def fatal_stderr(line)
      return unless line.include?("level=ERROR") && line.include?('message="stream error"')
      return if line.include?("small=true")
      raw = line[/error\.error="((?:[^"\\]|\\.)*)/, 1].to_s
      message = raw.gsub(/\bAI_\w+:\s*/, "").sub(/\AFailed after \d+ attempts\. Last error:\s*/, "")
                   .sub(%r{\s*(?:at\s+)?https?://\S*.*\z}m, "").strip
      message.presence || "model call failed"
    end

    def parse(line, &block)
      data = JSON.parse(line) rescue nil
      return unless data.is_a?(Hash)

      if !@session_reported && data["sessionID"].present?
        @session_reported = true
        yield Event.new(type: :session, text: data["sessionID"])
      end

      part = data["part"] || {}
      case data["type"]
      when "text"
        yield Event.new(type: :text, text: part["text"]) if part["text"].present?
      when "tool_use"
        state = part["state"] || {}
        call_id = part["callID"] || part["id"]
        yield Event.new(type: :tool_call, call_id: call_id, name: part["tool"],
                        arguments: state["input"], status: "requested")
        if %w[completed error].include?(state["status"])
          failed = state["status"] == "error"
          yield Event.new(type: :tool_result, call_id: call_id,
                          text: (failed ? state["error"] : state["output"]).to_s,
                          status: failed ? "error" : "ok")
        end
      when "error"
        # Only the message is kept: OpenCode error events also carry provider response headers.
        @last_error = data.dig("error", "data", "message").presence || data.dig("error", "name").to_s
      end
    end
  end
end
