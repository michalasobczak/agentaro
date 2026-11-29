class Group < ApplicationRecord
  has_many :projects, -> { order(:name) }, dependent: :destroy
  validates :name, presence: true
end
