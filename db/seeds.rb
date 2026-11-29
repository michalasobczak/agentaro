group = Group.find_or_create_by!(name: "Domyślna")
Project.find_or_create_by!(group: group, name: "agentaro2") do |p|
  p.working_dir = Rails.root.to_s
end
CliProvider.find_or_create_by!(key: "claude_code") do |p|
  p.name = "Claude Code"
  p.command = "claude"
  p.enabled = true
end
