# SPEC 003: archiwizacja = ukrycie bez usuwania. Przywrocenie wraca element na stare miejsce
# (pozycja nie jest zmieniana przy archiwizacji).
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
