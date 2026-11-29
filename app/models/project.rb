class Project < ApplicationRecord
  # Tryby akceptowane przez `claude --permission-mode` (sprawdzone w claude --help).
  PERMISSION_MODES = %w[acceptEdits auto dontAsk plan manual bypassPermissions].freeze

  include Archivable
  include Positioned

  belongs_to :group
  has_many :conversations, dependent: :destroy

  scope :ordered, -> { order(:position, :id) }

  def self.position_scope_for(project) = where(group_id: project.group_id)

  def busy? = conversations.joins(:messages).merge(Message.pending).exists?

  before_validation :normalize_working_dir

  validates :name, presence: true
  validates :working_dir, presence: true
  validates :permission_mode, inclusion: { in: PERMISSION_MODES }
  validate :working_dir_must_be_existing_absolute_dir

  private

  # "~" rozwiniete, koncowy "/" usuniety (SPEC 004 G6). Sciezki wzglednej nie zgadujemy.
  def normalize_working_dir
    path = working_dir.to_s.strip
    path = path.sub(/\A~(?=\/|\z)/, Dir.home) if path.start_with?("~")
    path = path.chomp("/") while path.length > 1 && path.end_with?("/")
    self.working_dir = path.presence
  end

  def working_dir_must_be_existing_absolute_dir
    return if working_dir.blank?
    return errors.add(:working_dir, "musi być ścieżką bezwzględną (zaczynać się od / lub ~)") unless working_dir.start_with?("/")
    errors.add(:working_dir, "nie istnieje jako katalog") unless File.directory?(working_dir)
  end
end
