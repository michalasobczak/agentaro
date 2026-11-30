class Project < ApplicationRecord
  # Modes accepted by `claude --permission-mode` (checked in claude --help).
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
  validates :shared_instructions, length: { maximum: Instructions::MAX_LENGTH }
  validate :working_dir_must_be_existing_absolute_dir
  validate :cli_prompts_within_limit

  # SPEC 013 G2: the project's own prompt for one CLI.
  def cli_prompt(provider_key) = (cli_prompts || {})[provider_key.to_s].presence

  def cli_prompts=(value)
    super(value.to_h.transform_keys(&:to_s).transform_values { |v| v.to_s.strip }.reject { |_, v| v.empty? })
  end

  private

  def cli_prompts_within_limit
    return unless (cli_prompts || {}).values.any? { |v| v.to_s.length > Instructions::MAX_LENGTH }
    errors.add(:cli_prompts, "are too long (at most #{Instructions::MAX_LENGTH} characters each)")
  end

  # "~" expanded, trailing "/" removed (SPEC 004 G6). Relative paths are not guessed.
  def normalize_working_dir
    path = working_dir.to_s.strip
    path = path.sub(/\A~(?=\/|\z)/, Dir.home) if path.start_with?("~")
    path = path.chomp("/") while path.length > 1 && path.end_with?("/")
    self.working_dir = path.presence
  end

  def working_dir_must_be_existing_absolute_dir
    return if working_dir.blank?
    return errors.add(:working_dir, "must be an absolute path (start with / or ~)") unless working_dir.start_with?("/")
    errors.add(:working_dir, "does not exist as a directory") unless File.directory?(working_dir)
  end
end
