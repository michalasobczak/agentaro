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
    return redirect_back_safely(alert: "Model odpowiada w jednej z rozmów tej grupy — poczekaj albo przerwij odpowiedź.") if @group.busy?
    @group.destroy
    redirect_back_safely(notice: "Usunięto grupę „#{@group.name}” razem z projektami i rozmowami.")
  end

  # Kolejnosc grup z przeciagania: ids[] w kolejnosci z ekranu.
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
