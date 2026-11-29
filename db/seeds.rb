CliProvider.find_or_create_by!(key: "claude_code") do |p|
  p.name = "Claude Code"
  p.command = "claude"
  p.enabled = true
end
CliProvider.find_or_create_by!(key: "opencode") do |p|
  p.name = "OpenCode"
  p.command = "opencode"
  p.enabled = true
  p.default_model = "opencode-go/deepseek-v4.1-flash"
end
