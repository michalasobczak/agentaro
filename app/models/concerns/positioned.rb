# SPEC 003: manual ordering. A new item goes to the end of its list.
module Positioned
  extend ActiveSupport::Concern

  class InvalidOrder < StandardError; end

  included do
    before_create :assign_last_position
  end

  class_methods do
    # The list within which the position counts (e.g. projects within a group).
    def position_scope_for(_record) = all

    # ids in on-screen order -> positions 1..N in one transaction.
    # extra: attributes set on all items (e.g. group_id when moving a project).
    def reorder!(ids, **extra)
      ids = Array(ids).map(&:to_i)
      raise InvalidOrder, "empty list" if ids.empty?
      raise InvalidOrder, "duplicate ids" if ids.uniq.size != ids.size
      records = where(id: ids).index_by(&:id)
      raise InvalidOrder, "unknown ids" if records.size != ids.size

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
