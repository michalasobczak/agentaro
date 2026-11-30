class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  before_action :drop_stale_appearance_cookies

  private

  # SPEC 014: themes are gone; an old theme cookie must not linger.
  def drop_stale_appearance_cookies
    Appearance::STALE_COOKIES.each { |name| cookies.delete(name) if cookies[name] }
  end

  # Go back to the previous page, unless it was a conversation that no longer exists
  # (deleted together with its project/group) - then go to the home page.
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
