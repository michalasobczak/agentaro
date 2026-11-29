# SPEC 003 G5: zarchiwizowane grupy, projekty i rozmowy z akcjami przywroc / usun.
class ArchiveController < ApplicationController
  def index
    @groups = Group.archived.order(archived_at: :desc).includes(projects: :conversations)
    @projects = Project.archived.order(archived_at: :desc).includes(:group, :conversations)
    @conversations = Conversation.archived.order(archived_at: :desc).includes(project: :group)
  end
end
