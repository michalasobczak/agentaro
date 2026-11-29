# SPEC 006: model suggestions for the conversation switcher.
class ProvidersController < ApplicationController
  def models
    provider = CliProvider.enabled.find_by!(key: params[:key])
    render json: { default: provider.default_model, models: provider.adapter_class.models(provider.command) }
  end
end
