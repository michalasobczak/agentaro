# SPEC 009 decision 1: add, remove or switch the model of channel participants.
class ParticipantsController < ApplicationController
  before_action :set_channel

  def create
    provider = CliProvider.enabled.find_by(key: params[:provider_key])
    return redirect_back_safely(alert: "Unknown or disabled CLI.") unless provider
    position = (@channel.participants.maximum(:position) || -1) + 1
    @channel.participants.create!(provider_key: provider.key, model: provider.default_model, position: position)
    refresh
  rescue ActiveRecord::RecordInvalid
    redirect_back_safely(alert: "#{provider.name} already takes part.")
  end

  def update
    participant = @channel.participants.find(params[:id])
    # SPEC 010 addendum: mute = neither speaks nor reads (also what is written meanwhile).
    if params.key?(:muted)
      ActiveModel::Type::Boolean.new.cast(params[:muted]) ? participant.mute! : participant.unmute!
      return refresh
    end
    model = params.dig(:participant, :model).to_s.strip.presence
    participant.update!(model: model)
    CliProvider.find_by(key: participant.provider_key)&.update!(default_model: model) if model
    refresh
  end

  def destroy
    return redirect_back_safely(alert: "Wait until the current statement ends or press Stop.") if @channel.busy?
    @channel.participants.find(params[:id]).destroy
    refresh
  end

  private

  def set_channel
    @channel = Conversation.find(params[:conversation_id])
    raise ActiveRecord::RecordNotFound unless @channel.channel?
  end

  def refresh
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace("participants-bar", partial: "channels/participants",
                                                                      locals: { conversation: @channel })
      end
      format.html { redirect_to @channel, status: :see_other }
    end
  end
end
