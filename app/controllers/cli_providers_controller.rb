# SPEC 013: the CLIs page — a system prompt (and default model) per CLI, used in every project.
# Saving replaces only that CLI's card: no page visit, so no stale Turbo copy of the form.
class CliProvidersController < ApplicationController
  def index
    @providers = CliProvider.order(:name)
  end

  def update
    provider = CliProvider.find(params[:id])
    attrs = params.require(:cli_provider).permit(:system_prompt, :default_model)
    attrs[:default_model] = attrs[:default_model].to_s.strip.presence if attrs.key?(:default_model)
    saved = provider.update(attrs)
    provider.reload if saved
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace("cli-#{provider.key}", partial: "cli_providers/card",
                                                  locals: { provider: provider, notice: ("Saved." if saved) }),
               status: saved ? :ok : :unprocessable_entity
      end
      format.html do
        next redirect_to(cli_providers_path(anchor: "cli-#{provider.key}"), notice: "#{provider.name} saved.") if saved
        @providers = CliProvider.order(:name)
        flash.now[:alert] = provider.errors.full_messages.to_sentence
        render :index, status: :unprocessable_entity
      end
    end
  end
end
