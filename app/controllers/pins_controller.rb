# SPEC 011: pin / unpin / reorder blocks of messages in a conversation's pins panel.
class PinsController < ApplicationController
  before_action :set_conversation

  def create
    message = @conversation.messages.find(params[:message_id])
    Pin.pin!(message, Integer(params[:block_index], exception: false) || -1)
    respond
  rescue Pin::Invalid => e
    render plain: e.message, status: :unprocessable_entity
  end

  def destroy
    @conversation.pins.find_by(id: params[:id])&.destroy
    respond
  end

  def reorder
    Pin.reorder!(@conversation, params[:ids])
    Pin.broadcast_board(@conversation)
    head :no_content
  rescue Pin::Invalid => e
    render plain: e.message, status: :unprocessable_entity
  end

  private

  def set_conversation
    @conversation = Conversation.find(params[:conversation_id])
  end

  # The requesting tab gets the new board in the response, other tabs over the stream.
  def respond
    Pin.broadcast_board(@conversation)
    @conversation.reload
    render turbo_stream: [
      turbo_stream.replace("pins-panel", partial: "pins/panel", locals: { conversation: @conversation }),
      turbo_stream.replace("pins-count", partial: "pins/count", locals: { conversation: @conversation })
    ]
  end
end
