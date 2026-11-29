# SPEC 003: reczna kolejnosc. Nowy element trafia na koniec swojej listy.
module Positioned
  extend ActiveSupport::Concern

  class InvalidOrder < StandardError; end

  included do
    before_create :assign_last_position
  end

  class_methods do
    # Zakres listy, w ktorej liczy sie pozycja (np. projekty w grupie).
    def position_scope_for(_record) = all

    # ids w kolejnosci z ekranu -> pozycje 1..N w jednej transakcji.
    # extra: atrybuty ustawiane wszystkim elementom (np. group_id przy przeniesieniu projektu).
    def reorder!(ids, **extra)
      ids = Array(ids).map(&:to_i)
      raise InvalidOrder, "pusta lista" if ids.empty?
      raise InvalidOrder, "powtórzone identyfikatory" if ids.uniq.size != ids.size
      records = where(id: ids).index_by(&:id)
      raise InvalidOrder, "nieznane identyfikatory" if records.size != ids.size

      transaction do
        ids.each_with_index { |id, i| records[id].update!(extra.merge(position: i + 1)) }
      end
    end
  end

  private

  def assign_last_position
    return if position.present?
    self.position = (self.class.position_scope_for(self).maximum(:position) || 0) + 1
  end
end
