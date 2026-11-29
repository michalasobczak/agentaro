# Shared SPEC 003 actions for groups and projects.
module Organizable
  extend ActiveSupport::Concern

  included do
    before_action :set_organized, only: %i[archive unarchive collapse]
  end

  def archive
    @organized.archive!
    redirect_back_safely(notice: "Archived \"#{@organized.name}\". You can find it in the Archive.")
  end

  def unarchive
    @organized.unarchive!
    redirect_back_safely(notice: "Restored \"#{@organized.name}\".")
  end

  # Collapse/expand from the sidebar (fetch from JS). collapsed=true|false
  def collapse
    @organized.update!(collapsed: ActiveModel::Type::Boolean.new.cast(params[:collapsed]))
    head :no_content
  end

  private

  def set_organized
    @organized = organized_class.find(params[:id])
  end
end
