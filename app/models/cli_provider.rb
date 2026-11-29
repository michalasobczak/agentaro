class CliProvider < ApplicationRecord
  validates :key, presence: true, uniqueness: true
  validates :command, presence: true
  scope :enabled, -> { where(enabled: true) }

  def adapter_class = Cli::Registry.adapter_class(key)

  # "Claude Code" or "OpenCode · opencode-go/deepseek-v4.1-flash"
  def self.label(key, model = nil)
    name = find_by(key: key)&.name || key.to_s
    model.present? ? "#{name} · #{model}" : name
  end
end
