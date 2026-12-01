require "test_helper"

# SPEC 014: the layout renders the stored light/dark/auto mode on <html> (first paint) and the toggle.
class AppearanceFlowTest < ActionDispatch::IntegrationTest
  test "defaults to auto mode with a single mode toggle and no theme picker" do
    get groups_path
    assert_select "html[data-mode=auto]"
    assert_select "html[data-theme]", 0
    assert_select "button.mode-toggle[data-controller=theme]", 1
    assert_select "details.appearance", 0
    assert_select "link[href*=tokens]"
    assert_select "link[href*=themes]", 0
  end

  test "stored mode is rendered on first paint, unknown values fall back" do
    cookies[Appearance::COOKIE_MODE] = "dark"
    get groups_path
    assert_select "html[data-mode=dark]"

    cookies[Appearance::COOKIE_MODE] = "<script>"
    get groups_path
    assert_select "html[data-mode=auto]"
  end

  test "hidden sidebar is rendered on first paint; groups page hides project paths" do
    get groups_path
    assert_select "html[data-sidebar]", 0
    assert_select "button.side-hide[data-action='sidebar#toggle']", 1
    assert_select "button.side-show", 1
    assert_select "a.side-link-add[href=?]", new_group_path
    assert_select "table.groups-table th", text: "Directory", count: 0

    cookies[:agentaro_sidebar] = "closed"
    get groups_path
    assert_select "html[data-sidebar=closed]"
  end

  test "full-width conversation is rendered on first paint" do
    project = Project.create!(group: Group.create!(name: "W"), name: "w", working_dir: Rails.root.to_s)
    conversation = Conversation.create!(project: project, mode: "single", provider_key: "claude_code")
    get conversation_path(conversation)
    assert_select "html[data-wide]", 0
    assert_select "button.wide-toggle[data-action='wide#toggle']", 1

    cookies[:agentaro_wide] = "1"
    get conversation_path(conversation)
    assert_select "html[data-wide='1']"
  end

  test "old theme cookies are dropped" do
    cookies["agentaro_theme"] = "hacker"
    cookies["agentaro_variant"] = "dark"
    get groups_path
    assert_select "html[data-theme]", 0
    assert_equal "", cookies["agentaro_theme"].to_s
    assert_equal "", cookies["agentaro_variant"].to_s
  end
end
