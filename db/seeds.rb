CliProvider.find_or_create_by!(key: "claude_code") do |p|
  p.name = "Claude Code"
  p.command = "claude"
  p.enabled = true
end
