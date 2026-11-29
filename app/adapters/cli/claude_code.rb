require "open3"
require "json"
require "timeout"

module Cli
  # Reference adapter: Claude Code (`claude -p --output-format stream-json`).
  # Event format confirmed against the real CLI (test/fixtures/files/claude_*.jsonl).
  class ClaudeCode < Base
    def stream(prompt:, cwd:, session_id: nil, resume: false, permission_mode: nil, system_prompt: nil,
               on_spawn: nil, &block)
      @last_error = nil
      argv = build_argv(session_id:, resume:, permission_mode:, system_prompt:)

      Open3.popen3(*argv, chdir: cwd) do |stdin, stdout, stderr, wait|
        # The CLI always writes UTF-8; do not depend on the server process locale.
        stdout.set_encoding(Encoding::UTF_8)
        stderr.set_encoding(Encoding::UTF_8)
        stdin.write(prompt.to_s.encode(Encoding::UTF_8))
        stdin.close
        err_reader = Thread.new { stderr.read }
        pid = wait.pid
        on_spawn&.call(pid)

        begin
          Timeout.timeout(timeout) do
            stdout.each_line { |line| parse(line, &block) }
          end
        rescue Timeout::Error
          Process.kill("TERM", pid) rescue nil
          raise Error, "timed out after #{timeout}s"
        end

        status = wait.value
        err = err_reader.value.to_s.strip
        if !status.success? || @last_error
          detail = @last_error.presence || err.presence || "unknown error"
          raise Error, "exit #{status.exitstatus}: #{detail}"
        end
      end
    end

    private

    def build_argv(session_id:, resume:, permission_mode:, system_prompt:)
      argv = [command, "-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages"]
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
