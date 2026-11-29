# Wspolne akcje SPEC 003 dla grup i projektow.
module Organizable
  extend ActiveSupport::Concern

  included do
    before_action :set_organized, only: %i[archive unarchive collapse]
  end

  def archive
    @organized.archive!
    redirect_back_safely(notice: "Zarchiwizowano „#{@organized.name}”. Znajdziesz to w Archiwum.")
  end

  def unarchive
    @organized.unarchive!
    redirect_back_safely(notice: "Przywrócono „#{@organized.name}”.")
  end

  # Zwiniecie/rozwiniecie z sidebara (fetch z JS). collapsed=true|false
  def collapse
    @organized.update!(collapsed: ActiveModel::Type::Boolean.new.cast(params[:collapsed]))
    head :no_content
  end

  private

  def set_organized
    @organized = organized_class.find(params[:id])
  end
end
