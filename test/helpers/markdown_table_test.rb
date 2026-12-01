require "test_helper"

class MarkdownTableTest < ActionView::TestCase
  include MarkdownHelper

  test "short cells are kept and only long text cells may wrap" do
    long = "a long explanation " * 5
    html = markdown("| Name | Score | Note |\n|---|---|---|\n| `spec_wide` | 65 | #{long} |\n| x | 1 | ok |")
    assert_includes html, "<td><code>spec_wide</code></td>"
    assert_includes html, "<td>65</td>"
    assert_includes html, "<td>ok</td>"
    assert_equal 1, html.scan('class="long"').size
    assert_includes html, %(class="long">#{long.strip}</td>)
  end
end
