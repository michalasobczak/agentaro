require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  setup { @group = Group.create!(name: "G") }

  test "defaults to acceptEdits" do
    assert_equal "acceptEdits", Project.new.permission_mode
  end

  test "rejects permission mode unknown to the CLI" do
    project = Project.new(group: @group, name: "P", working_dir: Rails.root.to_s, permission_mode: "yolo")
    refute project.valid?
    assert project.errors.added?(:permission_mode, :inclusion, value: "yolo")
  end
end
