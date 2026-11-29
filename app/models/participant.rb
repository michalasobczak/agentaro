# SPEC 009: a CLI (with its model) taking part in a discussion channel. One per CLI.
class Participant < ApplicationRecord
  STATES = %w[idle thinking speaking passed error].freeze
  # Author colors, by position (CSS classes .author-0 ... .author-5).
  COLORS = 6

  belongs_to :conversation

  validates :provider_key, presence: true, uniqueness: { scope: :conversation_id }
  validates :state, inclusion: { in: STATES }

  default_scope { order(:position, :id) }

  def provider = CliProvider.find_by!(key: provider_key)
  def effective_model = model.presence || CliProvider.find_by(key: provider_key)&.default_model
  def label = CliProvider.label(provider_key, effective_model)
  def name = CliProvider.find_by(key: provider_key)&.name || provider_key
  def color_index = position % COLORS

  # "@claude", "@codex", "@opencode": the first word of the CLI name, lowercased.
  def handle = name.split.first.to_s.downcase

  # --- mute (SPEC 010 addendum): neither speaks nor reads ---

  serialize :hidden_ranges, coder: JSON

  scope :unmuted, -> { where(muted: false) }

  def mute!
    return if muted?
    update!(muted: true, muted_since_id: conversation.messages.maximum(:id) || 0, state: "idle")
  end

  # Messages written while muted stay hidden from this participant.
  def unmute!
    return unless muted?
    upto = conversation.messages.maximum(:id) || 0
    ranges = Array(hidden_ranges) + [[muted_since_id.to_i, upto]]
    update!(muted: false, muted_since_id: nil, hidden_ranges: ranges)
  end

  # [[after_id, upto_id], ...] - messages with after_id < id <= upto_id are hidden; while muted,
  # everything after muted_since_id.
  def hidden_spans
    spans = Array(hidden_ranges).map { |a, b| [a.to_i, b.to_i] }
    spans << [muted_since_id.to_i, Float::INFINITY] if muted?
    spans
  end

  def hidden?(message_id) = hidden_spans.any? { |a, b| message_id > a && message_id <= b }
end
