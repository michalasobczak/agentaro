require "test_helper"

# SPEC 003: kolejnosc i archiwizacja (bramka Unit).
class OrganizationTest < ActiveSupport::TestCase
  setup do
    @a = Group.create!(name: "A")
    @b = Group.create!(name: "B")
  end

  def project(group, name) = Project.create!(group: group, name: name, working_dir: Rails.root.to_s)

  test "new group and project go to the end of their list" do
    c = Group.create!(name: "C")
    assert_equal [1, 2, 3], [@a, @b, c].map(&:position)
    p1 = project(@a, "p1")
    p2 = project(@a, "p2")
    q1 = project(@b, "q1")
    assert_equal [1, 2, 1], [p1, p2, q1].map(&:position)
  end

  test "reorder writes positions 1..N in the given order" do
    c = Group.create!(name: "C")
    Group.reorder!([c.id, @a.id, @b.id])
    assert_equal [c, @a, @b], Group.ordered.to_a
  end

  test "reorder moves a project to another group" do
    p1 = project(@a, "p1")
    q1 = project(@b, "q1")
    Project.reorder!([p1.id, q1.id], group_id: @b.id)
    assert_equal @b.id, p1.reload.group_id
    assert_equal [p1, q1], @b.projects.reload.to_a
  end

  test "reorder rejects unknown or duplicated ids" do
    assert_raises(Positioned::InvalidOrder) { Group.reorder!([@a.id, 999_999]) }
    assert_raises(Positioned::InvalidOrder) { Group.reorder!([@a.id, @a.id]) }
    assert_raises(Positioned::InvalidOrder) { Group.reorder!([]) }
  end

  test "archive hides, unarchive restores at the same position" do
    @a.archive!
    assert_equal [@b], Group.active.ordered.to_a
    assert_equal [@a], Group.archived.to_a
    @a.unarchive!
    assert_equal [@a, @b], Group.active.ordered.to_a
  end

  test "archiving a group keeps the archive state of its projects" do
    p1 = project(@a, "p1")
    p2 = project(@a, "p2")
    p2.archive!
    @a.archive!
    @a.unarchive!
    assert p1.reload.active?
    assert p2.reload.archived?
  end

  test "busy? detects a pending answer inside a group or project" do
    p1 = project(@a, "p1")
    conversation = Conversation.create!(project: p1, mode: "single", provider_key: "x")
    refute @a.busy?
    conversation.messages.create!(role: "assistant", content: "", status: "pending")
    assert @a.busy?
    assert p1.busy?
  end
end
