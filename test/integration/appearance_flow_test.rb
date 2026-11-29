require "test_helper"

# SPEC 008: the layout renders the stored theme/mode on <html> (first paint) and the selector.
class AppearanceFlowTest < ActionDispatch::IntegrationTest
  test "defaults to default theme in auto mode" do
    get groups_path
    assert_select "html[data-theme=default][data-mode=auto][data-variant=light]"
    assert_select "details.appearance button[data-theme-value-param]", Appearance::THEMES.size + Appearance::MODES.size
    assert_select "link[href*=themes]"
  end

  test "stored theme and mode are rendered on first paint" do
    cookies[Appearance::COOKIE_THEME] = "solarized"
    cookies[Appearance::COOKIE_MODE] = "dark"
    get groups_path
    assert_select "html[data-theme=solarized][data-mode=dark][data-variant=dark]"
  end

  test "auto uses the last variant reported by the browser, unknown values fall back" do
    cookies[Appearance::COOKIE_THEME] = "<script>"
    cookies[Appearance::COOKIE_VARIANT] = "dark"
    get groups_path
    assert_select "html[data-theme=default][data-mode=auto][data-variant=dark]"
  end
end
