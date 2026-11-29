class ProjectsController < ApplicationController
  include Organizable

  before_action :set_project, only: %i[show edit update destroy]
  before_action :load_groups, only: %i[new create edit update]

  # Wszystkie rozmowy projektu (sidebar pokazuje tylko 8 najnowszych).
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
    return redirect_back_safely(alert: "Model odpowiada w jednej z rozmów tego projektu — poczekaj albo przerwij odpowiedź.") if @project.busy?
    @project.destroy
    redirect_back_safely(notice: "Usunięto projekt „#{@project.name}” razem z rozmowami.")
  end

  # Kolejnosc projektow w grupie group_id (takze po przeniesieniu z innej grupy).
  def reorder
    group = Group.find_by(id: params[:group_id])
    return render plain: "nieznana grupa", status: :unprocessable_entity unless group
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
    params.require(:project).permit(:group_id, :name, :working_dir, :shared_instructions, :permission_mode)
  end
end
