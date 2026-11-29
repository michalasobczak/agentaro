# SPEC 004 G6. Lista katalogow dysku - tylko dla zadan z maszyny lokalnej.
class DirectoriesController < ApplicationController
  before_action { head :forbidden unless request.local? }

  def index
    render json: { home: Dir.home, paths: DirectoryCompletion.new(params[:q]).call }
  end
end
