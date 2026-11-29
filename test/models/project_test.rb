require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  setup { @group = Group.create!(name: "G") }

  test "defaults to full permissions (bypassPermissions)" do
    assert_equal "bypassPermissions", Project.new.permission_mode
  end

  test "working dir: tilde expanded and trailing slash removed" do
    project = Project.create!(group: @group, name: "P", working_dir: " ~/ ")
    assert_equal Dir.home, project.working_dir
    project.update!(working_dir: Rails.root.to_s + "//")
    assert_equal Rails.root.to_s, project.working_dir
  end

  test "working dir: relative path is rejected" do
    project = Project.new(group: @group, name: "P", working_dir: "app")
    refute project.valid?
    assert_match(/absolute path/, project.errors[:working_dir].join)
  end

  test "rejects permission mode unknown to the CLI" do
    project = Project.new(group: @group, name: "P", working_dir: Rails.root.to_s, permission_mode: "yolo")
    refute project.valid?
    assert project.errors.added?(:permission_mode, :inclusion, value: "yolo")
  end
end
