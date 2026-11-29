require "test_helper"

class MarkdownHelperTest < ActionView::TestCase
  test "renders bold, code block and GFM table" do
    html = markdown("**x**\n\n```rb\nputs 1\n```\n\n| a | b |\n|---|---|\n| 1 | 2 |")
    assert_includes html, "<strong>x</strong>"
    assert_match %r{<pre[^>]*><code>puts 1}, html
    assert_includes html, "<table>"
  end

  test "raw HTML from the model is escaped, never rendered" do
    html = markdown("text <script>alert(1)</script> and <div onclick=\"x()\">a</div>")
    refute_match(/<script/i, html)
    refute_match(/<div/i, html)
    assert_includes html, "&lt;script&gt;"
  end

  test "links open in a new tab and javascript links are dropped" do
    html = markdown("[ok](https://example.com) [bad](javascript:alert(1))")
    assert_includes html, %(<a target="_blank" rel="noopener noreferrer" href="https://example.com">ok</a>)
    refute_match(/javascript:/i, html)
  end

  test "accepts non UTF-8 tagged strings" do
    assert_includes markdown("**a**".dup.force_encoding("US-ASCII")), "<strong>a</strong>"
  end
end
