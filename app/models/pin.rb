# A pinned block of a message (SPEC 011): a snapshot shown in the conversation's pins panel.
class Pin < ApplicationRecord
  FORMATS = %w[markdown text].freeze
  EXCERPT = 120

  belongs_to :conversation
  belongs_to :message, optional: true

  validates :block_index, numericality: { greater_than_or_equal_to: 0 }
  validates :content, presence: true
  validates :format, inclusion: { in: FORMATS }
  validates :block_index, uniqueness: { scope: :message_id }, if: :message_id

  scope :ordered, -> { order(:position, :id) }

  class Invalid < StandardError; end

  # Pins block `index` of `message`; returns the existing pin when it is already pinned.
  def self.pin!(message, index)
    raise Invalid, "Only finished messages can be pinned." unless message.pinnable?
    existing = find_by(message_id: message.id, block_index: index)
    return existing if existing
    block = MessageBlocks.for_message(message)[index]
    raise Invalid, "No such paragraph." if block.nil? || index.negative?
    conversation = message.conversation
    create!(conversation: conversation, message: message, block_index: index, content: block,
            format: MessageBlocks.markdown?(message) ? "markdown" : "text",
            source: source_for(message),
            position: (conversation.pins.maximum(:position) || -1) + 1)
  end

  def self.reorder!(conversation, ids)
    ids = Array(ids).map(&:to_i)
    pins = conversation.pins.where(id: ids).index_by(&:id)
    raise Invalid, "Unknown pins." unless pins.size == ids.size
    transaction { ids.each_with_index { |id, i| pins[id].update_columns(position: i) } }
  end

  def self.source_for(message)
    "##{message.id} · #{message.author_label}"
  end

  def markdown? = format == "markdown"
  def key = "#{message_id}:#{block_index}"

  def excerpt
    content.gsub(/^\s*\|?[\s:|-]*-[\s:|-]*\|?\s*$/, "") # table separator rows
           .gsub(/^\s*(\#{1,6}|[-*+>]|\d+[.)]|\|)\s/, "").gsub(/^```.*$/, "")
           .gsub(/[`*_|]/, " ").squish.truncate(EXCERPT)
  end

  # Turbo Stream parts that show the pins: the panel and the counter in the header.
  def self.broadcast_board(conversation, broadcaster = Turbo::StreamsChannel)
    fresh = Conversation.find(conversation.id)
    broadcaster.broadcast_replace_to(fresh, target: "pins-panel", partial: "pins/panel", locals: { conversation: fresh })
    broadcaster.broadcast_replace_to(fresh, target: "pins-count", partial: "pins/count", locals: { conversation: fresh })
  end
end
