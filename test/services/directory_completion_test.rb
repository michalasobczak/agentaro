require "test_helper"

class DirectoryCompletionTest < ActiveSupport::TestCase
  setup do
    @root = Dir.mktmpdir("dc")
    %w[alpha Alpine .hidden beta].each { |d| Dir.mkdir(File.join(@root, d)) }
    File.write(File.join(@root, "alfa.txt"), "plik")
  end

  teardown { FileUtils.remove_entry(@root) }

  def complete(q) = DirectoryCompletion.new(q).call

  test "matches directories by prefix case-insensitively and skips files" do
    assert_equal [File.join(@root, "alpha"), File.join(@root, "Alpine")], complete(File.join(@root, "al"))
  end

  test "trailing slash lists children without hidden directories" do
    assert_equal %w[alpha Alpine beta].map { |d| File.join(@root, d) }, complete(@root + "/")
  end

  test "hidden directories only when the fragment starts with a dot" do
    assert_equal [File.join(@root, ".hidden")], complete(File.join(@root, "."))
  end

  test "tilde expands to the home directory" do
    assert complete("~/").all? { |p| p.start_with?(Dir.home + "/") }
  end

  test "relative or missing paths give no suggestions" do
    assert_empty complete("relative/path")
    assert_empty complete(File.join(@root, "nie-ma", "x"))
  end

  test "limit caps the number of suggestions" do
    assert_equal 1, DirectoryCompletion.new(@root + "/", limit: 1).call.size
  end
end
