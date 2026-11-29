class ConversationsController < ApplicationController
  before_action :load_form_data, only: %i[new create]
  before_action :set_conversation, only: %i[update destroy archive unarchive]

  def index
    @conversations = Conversation.active.includes(project: :group).recent.limit(30)
  end

  def new
    if @projects.empty?
      redirect_to(Group.exists? ? new_project_path : new_group_path,
                  notice: "Create a group and a project first.") and return
    end
    @conversation = Conversation.new(project_id: params[:project_id] || @projects.first.id,
                                     provider_key: @providers.first&.key)
  end

  # No form: "+" next to a project sends only project_id, the top button sends nothing
  # (then the project of the current / most recently active conversation). The CLI and model
  # come from the most recently active conversation in that project, else the first enabled
  # CLI (SPEC 006 decision 4).
  def create
    attrs = conversation_params.to_h
    attrs["project_id"] = default_project_id if attrs["project_id"].blank?
    if attrs["provider_key"].blank?
      last = Conversation.where(project_id: attrs["project_id"]).recent.first
      if last && @providers.any? { |p| p.key == last.provider_key }
        attrs["provider_key"] = last.provider_key
        attrs["model"] ||= last.model
      else
        attrs["provider_key"] = @providers.first&.key
      end
    end
    if attrs["project_id"].blank?
      redirect_to(Group.exists? ? new_project_path : new_group_path,
                  notice: "Create a group and a project first.") and return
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

  # SPEC 003: rename from the "⋯" menu. SPEC 006: switch the CLI/model from the header.
  def update
    attrs = params.fetch(:conversation, {}).permit(:title, :provider_key, :model)
    if attrs.key?(:title)
      title = attrs[:title].to_s.squish.truncate(120)
      @conversation.update!(title: title.presence)
    end
    return redirect_back_safely unless attrs.key?(:provider_key) || attrs.key?(:model)

    provider = CliProvider.enabled.find_by(key: attrs[:provider_key].presence || @conversation.provider_key)
    return redirect_back_safely(alert: "Unknown or disabled CLI.") unless provider
    switch_to(provider, attrs.key?(:model) ? attrs[:model].to_s.strip.presence : provider.default_model)
    redirect_back_safely
  end

  def archive
    return redirect_back_safely(alert: busy_message) if @conversation.busy?
    @conversation.archive!
    redirect_back_safely(notice: "Archived conversation \"#{@conversation.display_title}\".")
  end

  def unarchive
    @conversation.unarchive!
    redirect_back_safely(notice: "Restored conversation \"#{@conversation.display_title}\".")
  end

  def destroy
    return redirect_back_safely(alert: busy_message) if @conversation.busy?
    @conversation.destroy
    redirect_back_safely(notice: "Deleted conversation \"#{@conversation.display_title}\".")
  end

  # SPEC 004: stop the running answer. Does nothing when there is no running answer.
  def stop
    conversation = Conversation.find(params[:id])
    if (assistant = conversation.messages.pending.last)
      ConversationTurn.cancel(assistant.id)
    end
    head :no_content
  end

  private

  def set_conversation = @conversation = Conversation.find(params[:id])

  # Applies from the next turn; earlier answers keep their author. The CLI remembers the
  # model as its default, and the thread gets a note when it already has messages.
  def switch_to(provider, model)
    return if provider.key == @conversation.provider_key && model == @conversation.model
    had_messages = @conversation.messages.exists?
    @conversation.update!(provider_key: provider.key, model: model)
    provider.update!(default_model: model) if model.present?
    return unless had_messages
    @conversation.messages.create!(role: "system",
                                   content: "Switched to #{CliProvider.label(provider.key, @conversation.effective_model)}")
  end

  def busy_message = "The model is still answering in this conversation — wait or stop the answer (Stop)."

  def load_form_data
    @projects = Project.active.joins(:group).merge(Group.active).includes(:group)
                       .order("groups.position, projects.position")
    @providers = CliProvider.enabled.order(:name)
  end

  def conversation_params
    params.fetch(:conversation, {}).permit(:project_id, :provider_key, :model, :title)
  end

  def default_project_id
    Conversation.find_by(id: params[:from])&.project_id ||
      Conversation.active.recent.first&.project_id ||
      @projects.first&.id
  end
end
