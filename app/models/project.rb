class Project < ApplicationRecord
  belongs_to :group
  has_many :conversations, dependent: :destroy
  validates :name, presence: true
  validates :working_dir, presence: true
  validate :working_dir_must_exist

  private

  def working_dir_must_exist
    return if working_dir.blank? || File.directory?(working_dir)
    errors.add(:working_dir, "nie istnieje jako katalog")
  end
end
