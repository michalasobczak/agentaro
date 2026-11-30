# SPEC 014: the owner's light/dark/auto mode, stored in a cookie. Themes (SPEC 008) are gone;
# their old cookies are dropped by ApplicationController.
class Appearance
  MODES = %w[light dark auto].freeze
  COOKIE_MODE = "agentaro_mode"
  STALE_COOKIES = %w[agentaro_theme agentaro_variant].freeze

  attr_reader :mode

  def self.from_cookies(cookies)
    new(mode: cookies[COOKIE_MODE])
  end

  def initialize(mode: nil)
    @mode = MODES.include?(mode) ? mode : "auto"
  end

  def html_data = { mode: mode }
end
