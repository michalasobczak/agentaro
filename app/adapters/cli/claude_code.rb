require "open3"
require "json"
require "timeout"

module Cli
  # Reference adapter: Claude Code (`claude -p --output-format stream-json`).
  # Event format confirmed against the real CLI (test/fixtures/files/claude_*.jsonl).
  class ClaudeCode < Base
    MODEL_ALIASES = %w[opus sonnet haiku fable].freeze

    def self.streams_deltas? = true
    def self.reports_denials? = true
    def self.assigns_session_id? = true
    def self.system_prompt_on_resume? = true # --append-system-prompt on every turn
    def self.models(_command) = MODEL_ALIASES

    def stream(prompt:, cwd:, session_id: nil, resume: false, model: nil, permission_mode: nil,
               system_prompt: nil, on_spawn: nil, &block)
      argv = build_argv(session_id:, resume:, model:, permission_mode:, system_prompt:)
      @session_reported = false
      run_process(argv, prompt: prompt, cwd: cwd, on_spawn: on_spawn) { |line| parse(line, &block) }
    end

    private

    def build_argv(session_id:, resume:, model:, permission_mode:, system_prompt:)
      argv = [command, "-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages"]
      argv += ["--model", model] if model.present?
      argv += ["--permission-mode", permission_mode] if permission_mode.present?
      if session_id.present?
        argv += resume ? ["--resume", session_id] : ["--session-id", session_id]
      end
      argv += ["--append-system-prompt", system_prompt] if system_prompt.present?
      argv
    end

    def parse(line, &block)
      data = JSON.parse(line) rescue nil
      return unless data.is_a?(Hash)

      if !@session_reported && data["session_id"].present?
        @session_reported = true
        yield Event.new(type: :session, text: data["session_id"])
      end

      case data["type"]
      when "stream_event"
        delta = data.dig("event", "delta")
        if data.dig("event", "type") == "content_block_delta" && delta&.dig("type") == "text_delta"
          yield Event.new(type: :text_delta, text: delta["text"])
        end
      when "assistant"
        Array(data.dig("message", "content")).each do |part|
          case part["type"]
          when "text"
            yield Event.new(type: :text, text: part["text"])
          when "tool_use"
            yield Event.new(type: :tool_call, call_id: part["id"], name: part["name"],
                            arguments: part["input"], status: "requested")
          end
        end
      when "user"
        Array(data.dig("message", "content")).each do |part|
          next unless part.is_a?(Hash) && part["type"] == "tool_result"
          yield Event.new(type: :tool_result, call_id: part["tool_use_id"],
                          text: stringify(part["content"]),
                          status: part["is_error"] ? "error" : "ok")
        end
      when "result"
        Array(data["permission_denials"]).each do |denial|
          yield Event.new(type: :tool_denied, call_id: denial["tool_use_id"], name: denial["tool_name"],
                          arguments: denial["tool_input"], status: "denied")
        end
        failed = data["is_error"] || data["subtype"] != "success"
        @last_error = data["result"].to_s if failed
        yield Event.new(type: :done, text: data["result"], status: failed ? "error" : "ok")
      end
    end

    def stringify(content)
      return content if content.is_a?(String)
      Array(content).filter_map { |c| c["text"] if c.is_a?(Hash) }.join("\n")
    end
  end
end
