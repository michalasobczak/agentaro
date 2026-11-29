class MessagesController < ApplicationController
  # Wiadomosc zawsze trafia na czat od razu (SPEC 005). Jesli model wlasnie odpowiada,
  # zostaje w kolejce i trafi do niego w nastepnej turze.
  def create
    @conversation = Conversation.find(params[:conversation_id])
    @user_message, @assistant = ConversationTurn.start(@conversation, params[:content])
    ConversationTurnJob.set(wait: ConversationTurnJob::START_DELAY).perform_later(@assistant.id) if @assistant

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
