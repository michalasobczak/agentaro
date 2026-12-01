# SPEC 015: invite other CLIs into a single-model conversation (it becomes a channel).
class InvitesController < ApplicationController
  def create
    conversation = Conversation.find(params[:id])
    Discussion.convert!(conversation, params[:provider_keys])
    redirect_to conversation, status: :see_other
  rescue ConversationTurn::Invalid => e
    redirect_to conversation, alert: e.message, status: :see_other
  end
end
