# SPEC 003: archiving = hiding without deleting. Restoring puts the item back in its
# old place (position is not changed when archiving).
module Archivable
  extend ActiveSupport::Concern

  included do
    scope :active, -> { where(archived_at: nil) }
    scope :archived, -> { where.not(archived_at: nil) }
  end

  def archived? = archived_at.present?
  def active? = !archived?
  def archive! = update!(archived_at: Time.current)
  def unarchive! = update!(archived_at: nil)
end
