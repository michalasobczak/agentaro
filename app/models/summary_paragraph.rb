# SPEC 016: one entry of a channel's Summary tab. Level 0 is a part of a few minutes (written
# from messages); higher levels sum up a closed hour, 4-hour block or day (written from their
# children, which are then folded under them).
class SummaryParagraph < ApplicationRecord
  PART, HOUR, FOUR_HOURS, DAY = 0, 1, 2, 3
  LABELS = { PART => "Part", HOUR => "Hour", FOUR_HOURS => "4 hours", DAY => "Day" }.freeze
  SIZES = { HOUR => 1.hour, FOUR_HOURS => 4.hours, DAY => 1.day }.freeze

  belongs_to :conversation
  belongs_to :parent, class_name: "SummaryParagraph", optional: true
  has_many :children, class_name: "SummaryParagraph", foreign_key: :parent_id, dependent: :nullify

  validates :content, presence: true
  validates :first_message_id, :last_message_id, presence: true
  validates :level, inclusion: { in: LABELS.keys }

  # Every entry has its time span: the tree is built by it (an entry without one broke the page).
  before_validation :fill_times

  scope :ordered, -> { order(:started_at, :last_message_id, :id) }
  scope :parts, -> { where(level: PART) }

  def part? = level == PART

  # Start of the level's window holding `time`, in the owner's time zone.
  def self.window_start(level, time)
    t = time.in_time_zone
    case level
    when HOUR then t.beginning_of_hour
    when FOUR_HOURS then t.beginning_of_day.advance(hours: t.hour / 4 * 4)
    when DAY then t.beginning_of_day
    end
  end

  def self.window_end(level, start)
    level == DAY ? start.advance(days: 1) : start.advance(hours: SIZES[level] / 1.hour)
  end

  # "Mon 1 Dec", "Mon 1 Dec, 08:00–12:00", "Mon 1 Dec, 09:00–10:00".
  def self.window_label(level, start)
    day = I18n.l(start, format: "%a %-d %b")
    return day if level == DAY
    "#{day}, #{I18n.l(start, format: '%H:%M')}–#{I18n.l(window_end(level, start), format: '%H:%M')}"
  end

  def window_label = self.class.window_label(level, self.class.window_start(level, started_at))

  private

  def fill_times
    self.started_at ||= Message.find_by(id: first_message_id)&.created_at || created_at || Time.current
    self.ended_at ||= Message.find_by(id: last_message_id)&.created_at || started_at
  end
end
