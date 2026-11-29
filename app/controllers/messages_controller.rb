class MessagesController < ApplicationController
  def create
    conversation = Conversation.find(params[:conversation_id])
    ConversationTurn.new(conversation, params[:content]).call
    redirect_to conversation
  rescue ArgumentError => e
    redirect_to conversation, alert: e.message
  end
end
