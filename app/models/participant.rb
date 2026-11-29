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
end
