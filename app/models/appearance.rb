# SPEC 008: the owner's theme and mode, stored in cookies (decision 1).
# `variant` is the resolved light/dark: fixed for light/dark, for auto the last value the
# browser reported (cookie), corrected before first paint by an inline script in the layout.
class Appearance
  THEMES = %w[default hacker manager dev night black solarized].freeze
  MODES = %w[light dark auto].freeze
  VARIANTS = %w[light dark].freeze
  COOKIE_THEME = "agentaro_theme"
  COOKIE_MODE = "agentaro_mode"
  COOKIE_VARIANT = "agentaro_variant"

  attr_reader :theme, :mode, :variant

  def self.from_cookies(cookies)
    new(theme: cookies[COOKIE_THEME], mode: cookies[COOKIE_MODE], variant: cookies[COOKIE_VARIANT])
  end

  def initialize(theme: nil, mode: nil, variant: nil)
    @theme = THEMES.include?(theme) ? theme : "default"
    @mode = MODES.include?(mode) ? mode : "auto"
    @variant = @mode == "auto" ? (VARIANTS.include?(variant) ? variant : "light") : @mode
  end

  def html_data = { theme: theme, mode: mode, variant: variant }
end
