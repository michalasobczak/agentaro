class GroupsController < ApplicationController
  before_action :set_group, only: %i[edit update destroy]

  def index
    @groups = Group.includes(projects: :conversations).order(:name)
  end

  def new
    @group = Group.new
  end

  def create
    @group = Group.new(group_params)
    if @group.save
      redirect_to new_project_path(group_id: @group.id), notice: "Grupa „#{@group.name}” utworzona. Dodaj do niej projekt."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit; end

  def update
    if @group.update(group_params)
      redirect_to groups_path, notice: "Zapisano grupę."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @group.destroy
    redirect_to groups_path, notice: "Usunięto grupę „#{@group.name}” razem z projektami i rozmowami.", status: :see_other
  end

  private

  def set_group = @group = Group.find(params[:id])
  def group_params = params.require(:group).permit(:name)
end
