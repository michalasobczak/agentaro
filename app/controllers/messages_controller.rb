class MessagesController < ApplicationController
  # Opoznienie startu joba: odpowiedz HTTP (dodanie wiadomosci do strony) musi dotrzec
  # do przegladarki przed pierwszym broadcastem, inaczej szybki blad CLI moglby zginac.
  JOB_DELAY = 1.second

  def create
    @conversation = Conversation.find(params[:conversation_id])
    @user_message, @assistant = ConversationTurn.start(@conversation, params[:content])
    ConversationTurnJob.set(wait: JOB_DELAY).perform_later(@assistant.id)

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to @conversation, status: :see_other }
    end
  rescue ConversationTurn::Invalid, ConversationTurn::Busy => e
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace("composer", partial: "conversations/composer",
                                                  locals: { conversation: @conversation, error: e.message })
      end
      format.html { redirect_to @conversation, alert: e.message, status: :see_other }
    end
  end
end
