# SPEC 013: the CLIs page — a system prompt (and default model) per CLI, used in every project.
class CliProvidersController < ApplicationController
  def index
    @providers = CliProvider.order(:name)
  end

  def update
    provider = CliProvider.find(params[:id])
    attrs = params.require(:cli_provider).permit(:system_prompt, :default_model)
    attrs[:default_model] = attrs[:default_model].to_s.strip.presence if attrs.key?(:default_model)
    if provider.update(attrs)
      redirect_to cli_providers_path(anchor: "cli-#{provider.key}"), notice: "#{provider.name} saved."
    else
      @providers = CliProvider.order(:name)
      flash.now[:alert] = provider.errors.full_messages.to_sentence
      render :index, status: :unprocessable_entity
    end
  end
end
