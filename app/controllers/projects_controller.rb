class ProjectsController < ApplicationController
  include Organizable

  before_action :set_project, only: %i[show edit update destroy]
  before_action :load_groups, only: %i[new create edit update]

  # All conversations of the project (the sidebar shows only the 8 most recent).
  def show
    @conversations = @project.conversations.active.recent
    @archived_count = @project.conversations.archived.count
  end

  def new
    @project = Project.new(group_id: params[:group_id], permission_mode: "bypassPermissions")
  end

  def create
    @project = Project.new(project_params)
    if @project.save
      redirect_to new_conversation_path(project_id: @project.id), notice: "Project \"#{@project.name}\" created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit; end

  def update
    if @project.update(project_params)
      redirect_to groups_path, notice: "Project saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    return redirect_back_safely(alert: "The model is answering in one of this project's conversations — wait or stop the answer.") if @project.busy?
    @project.destroy
    redirect_back_safely(notice: "Deleted project \"#{@project.name}\" with its conversations.")
  end

  # Order of projects in group group_id (also after moving in from another group).
  def reorder
    group = Group.find_by(id: params[:group_id])
    return render plain: "unknown group", status: :unprocessable_entity unless group
    Project.reorder!(params[:ids], group_id: group.id)
    head :no_content
  rescue Positioned::InvalidOrder => e
    render plain: e.message, status: :unprocessable_entity
  end

  private

  def organized_class = Project
  def set_project = @project = Project.find(params[:id])
  def load_groups = @groups = Group.active.ordered

  def project_params
    params.require(:project).permit(:group_id, :name, :working_dir, :shared_instructions, :permission_mode, cli_prompts: {})
  end
end
