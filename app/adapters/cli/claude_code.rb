require "open3"
require "json"
require "timeout"

module Cli
  # Adapter referencyjny: Claude Code (`claude -p ... --output-format stream-json`).
  class ClaudeCode < Base
    def stream(prompt:, cwd:, &block)
      argv = [command, "-p", prompt, "--output-format", "stream-json", "--verbose"]

      Open3.popen3(*argv, chdir: cwd) do |stdin, stdout, stderr, wait|
        stdin.close
        err_reader = Thread.new { stderr.read }
        pid = wait.pid

        begin
          Timeout.timeout(timeout) do
            stdout.each_line { |line| parse(line, &block) }
          end
        rescue Timeout::Error
          Process.kill("TERM", pid) rescue nil
          raise Error, "timeout po #{timeout}s"
        end

        status = wait.value
        err = err_reader.value.to_s.strip
        if !status.success? || @last_error
          detail = err.presence || @last_error || "nieznany błąd"
          raise Error, "exit #{status.exitstatus}: #{detail}"
        end
      end
    end

    private

    def parse(line, &block)
      data = JSON.parse(line) rescue nil
      return unless data.is_a?(Hash)

      case data["type"]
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
          next unless part["type"] == "tool_result"
          yield Event.new(type: :tool_result, call_id: part["tool_use_id"],
                          text: stringify(part["content"]),
                          status: part["is_error"] ? "error" : "ok")
        end
      when "result"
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
