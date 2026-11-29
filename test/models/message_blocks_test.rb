# encoding: utf-8
require "test_helper"

# SPEC 011 G1: pinnable blocks.
class MessageBlocksTest < ActiveSupport::TestCase
  test "markdown splits into top-level blocks; lists, tables and code stay whole" do
    text = "# Title\n\nFirst line\nsame paragraph.\n\n- a\n  - nested\n- b\n\n| x | y |\n|---|---|\n| 1 | 2 |\n\n```rb\nputs 1\n\nputs 2\n```\n\n> quote"
    blocks = MessageBlocks.split(text)
    assert_equal ["# Title", "First line\nsame paragraph.", "- a\n  - nested\n- b", "| x | y |\n|---|---|\n| 1 | 2 |",
                  "```rb\nputs 1\n\nputs 2\n```", "> quote"], blocks
  end

  test "plain text splits at blank lines; CRLF and non-ASCII are handled" do
    assert_equal ["Zażółć gęślą", "jaźń\nlinia"], MessageBlocks.split("Zażółć gęślą\r\n\r\n\r\njaźń\r\nlinia\r\n", markdown: false)
    assert_equal ["Zażółć"], MessageBlocks.split("Zażółć".dup.force_encoding("UTF-8"))
  end

  test "empty text has no blocks" do
    assert_empty MessageBlocks.split("  \n ")
    assert_empty MessageBlocks.split(nil, markdown: false)
  end
end
