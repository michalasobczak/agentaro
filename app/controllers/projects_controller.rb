class ProjectsController < ApplicationController
  before_action :set_project, only: %i[edit update destroy]
  before_action :load_groups, only: %i[new create edit update]

  def new
    @project = Project.new(group_id: params[:group_id], permission_mode: "bypassPermissions")
  end

  def create
    @project = Project.new(project_params)
    if @project.save
      redirect_to new_conversation_path(project_id: @project.id), notice: "Projekt „#{@project.name}” utworzony."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit; end

  def update
    if @project.update(project_params)
      redirect_to groups_path, notice: "Zapisano projekt."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @project.destroy
    redirect_to groups_path, notice: "Usunięto projekt „#{@project.name}” razem z rozmowami.", status: :see_other
  end

  private

  def set_project = @project = Project.find(params[:id])
  def load_groups = @groups = Group.order(:name)

  def project_params
    params.require(:project).permit(:group_id, :name, :working_dir, :shared_instructions, :permission_mode)
  end
end
