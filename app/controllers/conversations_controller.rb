class ConversationsController < ApplicationController
  def index
    @conversations = Conversation.includes(:project).order(created_at: :desc)
  end

  def new
    @conversation = Conversation.new(mode: "single", provider_key: "claude_code")
    @projects = Project.order(:name)
    @providers = CliProvider.enabled.order(:name)
  end

  def create
    @conversation = Conversation.new(conversation_params.merge(mode: "single"))
    if @conversation.save
      redirect_to @conversation
    else
      @projects = Project.order(:name)
      @providers = CliProvider.enabled.order(:name)
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @conversation = Conversation.includes(messages: :tool_calls).find(params[:id])
    @providers = CliProvider.enabled.order(:name)
  end

  private

  def conversation_params
    params.require(:conversation).permit(:project_id, :provider_key, :title)
  end
end
