# SPEC 003 G5: archived groups, projects and conversations with restore / delete actions.
class ArchiveController < ApplicationController
  def index
    @groups = Group.archived.order(archived_at: :desc).includes(projects: :conversations)
    @projects = Project.archived.order(archived_at: :desc).includes(:group, :conversations)
    @conversations = Conversation.archived.order(archived_at: :desc).includes(project: :group)
  end
end
