class ConversationsController < ApplicationController
  before_action :load_form_data, only: %i[new create]

  def index
    @conversations = Conversation.includes(project: :group).order(created_at: :desc).limit(30)
  end

  def new
    if @projects.empty?
      redirect_to(Group.exists? ? new_project_path : new_group_path,
                  notice: "Najpierw utwórz grupę i projekt.") and return
    end
    @conversation = Conversation.new(project_id: params[:project_id] || @projects.first.id,
                                     provider_key: @providers.first&.key)
  end

  # Bez formularza: "+" przy projekcie przekazuje tylko project_id, gorny przycisk nic
  # (wtedy projekt bieżącej / ostatnio aktywnej rozmowy). Model = pierwszy wlaczony CLI.
  def create
    attrs = conversation_params.to_h
    attrs["project_id"] = default_project_id if attrs["project_id"].blank?
    attrs["provider_key"] = @providers.first&.key if attrs["provider_key"].blank?
    if attrs["project_id"].blank?
      redirect_to(Group.exists? ? new_project_path : new_group_path,
                  notice: "Najpierw utwórz grupę i projekt.") and return
    end

    @conversation = Conversation.new(attrs.merge("mode" => "single"))
    first_message = params[:first_message].to_s.strip

    if @conversation.save
      if first_message.present?
        _user, assistant = ConversationTurn.start(@conversation, first_message)
        ConversationTurnJob.set(wait: ConversationTurnJob::START_DELAY).perform_later(assistant.id)
      end
      redirect_to @conversation, status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @conversation = Conversation.includes(project: :group, messages: :tool_calls).find(params[:id])
  end

  # SPEC 004: przerwanie trwajacej odpowiedzi. Bez trwajacej odpowiedzi nic nie robi.
  def stop
    conversation = Conversation.find(params[:id])
    if (assistant = conversation.messages.pending.last)
      ConversationTurn.cancel(assistant.id)
    end
    head :no_content
  end

  private

  def load_form_data
    @projects = Project.includes(:group).order("groups.name, projects.name").references(:group)
    @providers = CliProvider.enabled.order(:name)
  end

  def conversation_params
    params.fetch(:conversation, {}).permit(:project_id, :provider_key, :title)
  end

  def default_project_id
    Conversation.find_by(id: params[:from])&.project_id ||
      Conversation.order(updated_at: :desc).first&.project_id ||
      Project.order(:id).first&.id
  end
end
