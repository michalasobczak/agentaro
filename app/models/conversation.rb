class Conversation < ApplicationRecord
  include Archivable

  belongs_to :project
  has_many :messages, -> { order(:id) }, dependent: :destroy
  has_many :cli_sessions, dependent: :destroy

  validates :provider_key, presence: true
  validates :mode, inclusion: { in: %w[single] }

  # Most recently active first (updated_at is touched on every message).
  scope :recent, -> { order(updated_at: :desc, id: :desc) }

  def provider
    CliProvider.find_by!(key: provider_key)
  end

  # Model used for the next turn: chosen in the switcher, else the CLI's default (SPEC 006).
  def effective_model
    model.presence || CliProvider.find_by(key: provider_key)&.default_model
  end

  def busy?
    messages.pending.exists?
  end

  def display_title
    title.presence || "Conversation ##{id}"
  end
end
