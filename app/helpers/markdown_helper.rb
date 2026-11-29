# Markdown in model answers (SPEC 004 G1-G3).
module MarkdownHelper
  MARKDOWN_OPTIONS = {
    extension: { table: true, strikethrough: true, autolink: true, tasklist: true },
    # Raw HTML from the model is shown as text, never executed.
    render: { unsafe: false, escape: true }
  }.freeze

  ALLOWED_TAGS = %w[p br hr h1 h2 h3 h4 h5 h6 strong em del s b i a code pre blockquote
                    ul ol li input table thead tbody tr th td span].freeze
  ALLOWED_ATTRIBUTES = %w[href title lang start type checked disabled align].freeze

  def markdown(text)
    source = text.to_s.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
    html = Commonmarker.to_html(source, options: MARKDOWN_OPTIONS, plugins: { syntax_highlighter: nil })
    safe = sanitize(html, tags: ALLOWED_TAGS, attributes: ALLOWED_ATTRIBUTES)
    # Links from answers open in a new tab (fixed attributes added after sanitizing).
    safe.gsub("<a href=", '<a target="_blank" rel="noopener noreferrer" href=').html_safe
  end
end
