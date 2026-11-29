class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  private

  # Powrot na poprzednia strone, chyba ze byla to rozmowa, ktorej juz nie ma (skasowana
  # razem z projektem/grupa) - wtedy strona glowna.
  def redirect_back_safely(notice: nil, alert: nil)
    path = URI.parse(request.referer.to_s).path rescue nil
    gone = path&.match(%r{\A/conversations/(\d+)}) && !Conversation.exists?(Regexp.last_match(1))
    if gone || path.blank?
      redirect_to root_path, notice: notice, alert: alert, status: :see_other
    else
      redirect_back fallback_location: root_path, notice: notice, alert: alert, status: :see_other
    end
  end
end
