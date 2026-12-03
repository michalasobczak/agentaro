class Message < ApplicationRecord
  # queued - a user message sent while the model was answering; delivered in the next turn.
  STATUSES = %w[pending queued ok error].freeze
  # system - a note in the thread (e.g. "Switched to OpenCode"); never sent to a CLI.
  ROLES = %w[user assistant system].freeze
  # nil - ordinary message. Channels (SPEC 009/010): analysis, command (owner's /command),
  # proposal (vote phase 1, letter in `author`), vote_result, conclusion.
  KINDS = %w[analysis command proposal vote_result conclusion].freeze
  # Kinds participants read as part of the discussion (besides ordinary messages).
  DISCUSSION_KINDS = %w[proposal conclusion vote_result].freeze

  belongs_to :conversation, touch: true # conversation.updated_at = last activity
  has_many :tool_calls, -> { order(:id) }, dependent: :destroy
  has_many :pins # SPEC 011 (the database keeps the snapshot when a message goes)

  validates :role, inclusion: { in: ROLES }
  validates :status, inclusion: { in: STATUSES }
  validates :kind, inclusion: { in: KINDS }, allow_nil: true

  scope :pending, -> { where(status: "pending") }

  def pending? = status == "pending"
  def queued? = status == "queued"
  def error? = status == "error"
  def analysis? = kind == "analysis"
  def command? = kind == "command"
  def proposal? = kind == "proposal"
  def conclusion? = kind == "conclusion"
  def vote_result? = kind == "vote_result"
  # A card written by the app or on its request, not a turn of the discussion.
  def card? = analysis? || conclusion? || vote_result?

  # SPEC 011: blocks of finished owner and model messages can be pinned (not while streaming).
  def pinnable? = status == "ok" && %w[user assistant].include?(role) && !command? && content.present?

  # SPEC 016: what the channel's Summary tab lists (same messages that can be pinned).
  def summarizable? = pinnable?

  # Content as one line of plain text: no code blocks, table rows or Markdown marks.
  def plain_text
    text = content.to_s.gsub(/```.*?(```|\z)/m, " ")
    text = text.lines.reject { |l| l.lstrip.start_with?("|") }.join(" ")
    text.gsub(/!?\[([^\]]*)\]\([^)]*\)/, '\\1').gsub(/[#*_`>~]+/, "").squish
  end

  # The Summary tab's line: the model's sentence, or the first sentence of the message.
  def summary_line
    return summary if summary.present?
    text = plain_text
    (text[/\A.+?[.!?](?=\s|\z)/] || text).truncate(Summaries::OWN_MAX)
  end

  # Who wrote it: "You" or the CLI (and model) that produced the answer (SPEC 006 G5).
  def author_label
    return "You" if role == "user"
    cli = CliProvider.label(provider.presence || conversation.provider_key, model)
    case kind
    when "analysis" then "Analysis · #{cli}"
    when "conclusion" then "Conclusion · #{cli}"
    when "proposal" then "Proposal #{author} · #{cli}"
    when "vote_result" then "Vote result"
    else cli
    end
  end
end
