class CliProvider < ApplicationRecord
  validates :key, presence: true, uniqueness: true
  validates :command, presence: true
  scope :enabled, -> { where(enabled: true) }
  validates :system_prompt, length: { maximum: Instructions::MAX_LENGTH }

  # The command exists: an absolute executable path or a name found on PATH.
  def found?
    return File.executable?(command) if command.include?("/")
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).any? { |dir| File.executable?(File.join(dir, command)) }
  end

  def adapter_class = Cli::Registry.adapter_class(key)

  # "Claude Code" or "OpenCode · opencode-go/deepseek-v4.1-flash"
  def self.label(key, model = nil)
    name = find_by(key: key)&.name || key.to_s
    model.present? ? "#{name} · #{model}" : name
  end
end
