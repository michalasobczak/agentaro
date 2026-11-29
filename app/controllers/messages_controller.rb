class MessagesController < ApplicationController
  # A message always goes to the chat right away (SPEC 005). If the model is answering,
  # it is queued and delivered to the model in the next turn.
  def create
    @conversation = Conversation.find(params[:conversation_id])
    if @conversation.channel?
      @user_message = Discussion.post!(@conversation, params[:content])
    else
      @user_message, @assistant = ConversationTurn.start(@conversation, params[:content])
      ConversationTurnJob.set(wait: ConversationTurnJob::START_DELAY).perform_later(@assistant.id) if @assistant
    end

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to @conversation, status: :see_other }
    end
  rescue ConversationTurn::Invalid => e
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.update("composer-error", html: %(<div class="flash alert">#{ERB::Util.h(e.message)}</div>).html_safe)
      end
      format.html { redirect_to @conversation, alert: e.message, status: :see_other }
    end
  end
end
