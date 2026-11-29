require "json"

module Cli
  # OpenAI Codex CLI adapter (`codex exec --json`), SPEC 007.
  # Event format confirmed against Codex CLI 0.171.0-alpha.13 (test/fixtures/files/codex_*.jsonl):
  # thread.started (thread_id), turn.started, item.started / item.completed (agent_message,
  # command_execution, file_change, error = warning, ...), turn.completed, turn.failed, error.
  # Messages arrive whole (no deltas); the thread id is assigned by Codex.
  class Codex < Base
    # Codex ships inside the ChatGPT app and is usually not on PATH (SPEC 007 decision 1).
    APP_PATH = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex".freeze
    MODELS_TTL = 600 # s
    @models_cache = {}
    @models_lock = Mutex.new

    class << self
      # `codex` from PATH, else the ChatGPT app binary, else nil.
      def detect_command
        on_path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).any? do |dir|
          File.executable?(File.join(dir, "codex"))
        end
        return "codex" if on_path
        APP_PATH if File.executable?(APP_PATH)
      end

      # Models the account can pick, from Codex's own cache (SPEC 007 decision 4).
      def models(_command = nil)
        path = models_cache_path
        @models_lock.synchronize do
          cached = @models_cache[path]
          return cached[:list] if cached && cached[:at] > Time.now - MODELS_TTL
          list = read_models(path)
          @models_cache[path] = { list: list, at: Time.now } if list.any?
          list
        end
      end

      def models_cache_path
        File.join(ENV["CODEX_HOME"].presence || File.expand_path("~/.codex"), "models_cache.json")
      end

      def reset_models_cache! = @models_lock.synchronize { @models_cache.clear }

      private

      def read_models(path)
        data = JSON.parse(File.read(path, encoding: "UTF-8"))
        Array(data["models"]).select { |m| m.is_a?(Hash) && m["visibility"] != "hide" }
                             .filter_map { |m| m["slug"].presence }
      rescue StandardError
        []
      end
    end

    def stream(prompt:, cwd:, session_id: nil, resume: false, model: nil, permission_mode: nil,
               system_prompt: nil, on_spawn: nil, &block)
      resuming = resume && session_id.present?
      argv = [command, "exec", "--json", "--skip-git-repo-check"]
      argv << "resume" if resuming
      argv += ["-m", model] if model.present?
      argv += permission_args(permission_mode, resuming)
      argv << session_id if resuming
      argv << "-" # prompt from stdin
      # `codex exec` has no system prompt flag: project instructions open a new session.
      prompt = "Project instructions:\n#{system_prompt}\n\n#{prompt}" if system_prompt.present? && !resuming

      @started = {}
      run_process(argv, prompt: prompt, cwd: cwd, on_spawn: on_spawn) { |line| parse(line, &block) }
      yield Event.new(type: :done, status: "ok")
    end

    private

    # SPEC 007 decision 3. `resume` has no -s flag, so the sandbox goes through -c there.
    def permission_args(mode, resuming)
      return ["--dangerously-bypass-approvals-and-sandbox"] if mode == "bypassPermissions"
      sandbox = mode == "plan" ? "read-only" : "workspace-write"
      resuming ? ["-c", %(sandbox_mode="#{sandbox}")] : ["-s", sandbox]
    end

    def parse(line, &block)
      data = JSON.parse(line) rescue nil
      return unless data.is_a?(Hash)

      case data["type"]
      when "thread.started"
        yield Event.new(type: :session, text: data["thread_id"]) if data["thread_id"].present?
      when "item.started"
        item_started(data["item"] || {}, &block)
      when "item.completed"
        item_completed(data["item"] || {}, &block)
      when "turn.failed"
        @last_error = data.dig("error", "message").presence || @last_error
      when "error"
        @last_error = data["message"].presence || @last_error
      end
    end

    def item_started(item, &block)
      return if %w[agent_message reasoning error].include?(item["type"])
      tool_call(item, &block)
    end

    def item_completed(item, &block)
      case item["type"]
      when "agent_message"
        yield Event.new(type: :text, text: item["text"]) if item["text"].present?
      when "reasoning"
        nil
      when "error"
        Rails.logger.info("[Codex] warning: #{item['message']}")
      else
        tool_call(item, &block) unless @started[item["id"]]
        yield Event.new(type: :tool_result, call_id: item["id"], text: result_text(item),
                        status: failed?(item) ? "error" : "ok")
      end
    end

    def tool_call(item)
      @started[item["id"]] = true
      name, arguments = describe(item)
      yield Event.new(type: :tool_call, call_id: item["id"], name: name, arguments: arguments, status: "requested")
    end

    def describe(item)
      case item["type"]
      when "command_execution" then ["shell", { "command" => item["command"] }]
      when "file_change" then ["edit", { "changes" => item["changes"] }]
      else [item["type"].to_s.presence || "tool", item.except("id", "type", "status")]
      end
    end

    def result_text(item)
      case item["type"]
      when "command_execution"
        out = item["aggregated_output"].to_s
        code = item["exit_code"]
        code && code != 0 ? "#{out}\n(exit code #{code})".strip : out
      when "file_change"
        Array(item["changes"]).map { |c| "#{c['kind']} #{c['path']}" }.join("\n")
      else
        (item["result"] || item["output"] || item["error"] || "").then { |v| v.is_a?(String) ? v : v.to_json }
      end
    end

    def failed?(item)
      item["status"] == "failed" || (item["type"] == "command_execution" && item["exit_code"].to_i != 0)
    end
  end
end
