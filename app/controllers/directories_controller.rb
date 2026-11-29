# SPEC 004 G6. Directory listing - local requests only.
class DirectoriesController < ApplicationController
  before_action { head :forbidden unless request.local? }

  def index
    render json: { home: Dir.home, paths: DirectoryCompletion.new(params[:q]).call }
  end
end
