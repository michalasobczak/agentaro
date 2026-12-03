class Conversation < ApplicationRecord
  include Archivable

  belongs_to :project
  has_many :messages, -> { order(:id) }, dependent: :destroy
  has_many :cli_sessions, dependent: :destroy
  has_many :participants, dependent: :destroy
  has_many :pins, dependent: :delete_all # SPEC 011
  has_many :summary_paragraphs, dependent: :delete_all # SPEC 016

  validates :provider_key, presence: true
  validates :mode, inclusion: { in: %w[single channel] }

  # Most recently active first (updated_at is touched on every message).
  scope :recent, -> { order(updated_at: :desc, id: :desc) }

  def provider
    CliProvider.find_by!(key: provider_key)
  end

  # Model used for the next turn: chosen in the switcher, else the CLI's default (SPEC 006).
  def effective_model
    model.presence || CliProvider.find_by(key: provider_key)&.default_model
  end

  def channel? = mode == "channel"

  # A channel is busy while a race for the floor or a statement runs (SPEC 009).
  def busy?
    messages.pending.exists? || (channel? && Discussion::Race.running?(id))
  end

  def display_title
    title.presence || (channel? ? "Channel ##{id}" : "Conversation ##{id}")
  end
end
