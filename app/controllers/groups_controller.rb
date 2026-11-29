class GroupsController < ApplicationController
  include Organizable

  before_action :set_group, only: %i[edit update destroy]

  def index
    @groups = Group.active.ordered.includes(projects: :conversations)
  end

  def new
    @group = Group.new
  end

  def create
    @group = Group.new(group_params)
    if @group.save
      redirect_to new_project_path(group_id: @group.id), notice: "Group \"#{@group.name}\" created. Add a project to it."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit; end

  def update
    if @group.update(group_params)
      redirect_to groups_path, notice: "Group saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    return redirect_back_safely(alert: "The model is answering in one of this group's conversations — wait or stop the answer.") if @group.busy?
    @group.destroy
    redirect_back_safely(notice: "Deleted group \"#{@group.name}\" with its projects and conversations.")
  end

  # Group order from drag & drop: ids[] in on-screen order.
  def reorder
    Group.reorder!(params[:ids])
    head :no_content
  rescue Positioned::InvalidOrder => e
    render plain: e.message, status: :unprocessable_entity
  end

  private

  def organized_class = Group
  def set_group = @group = Group.find(params[:id])
  def group_params = params.require(:group).permit(:name)
end
