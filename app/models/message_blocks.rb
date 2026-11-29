# Top-level blocks of a message (SPEC 011 G1): the unit that can be pinned.
#
# Markdown answers are split along the Commonmarker AST (paragraph, list, table, code block,
# heading, quote...) by source lines, so a nested list or a fenced code block is one block.
# Plain text (owner messages) is split at blank lines. The same split is used for rendering
# the thread and for the pinned snapshot, so block indexes always agree.
module MessageBlocks
  module_function

  def split(text, markdown: true)
    source = normalize(text)
    return [] if source.strip.empty?
    markdown ? markdown_blocks(source) : source.split(/\n[ \t]*\n+/).map(&:strip).reject(&:empty?)
  end

  def for_message(message)
    split(message.content, markdown: markdown?(message))
  end

  def markdown?(message) = message.role == "assistant"

  def normalize(text)
    text.to_s.encode(Encoding::UTF_8, invalid: :replace, undef: :replace).gsub("\r\n", "\n")
  end

  def markdown_blocks(source)
    lines = source.lines
    doc = Commonmarker.parse(source, options: { extension: MarkdownHelper::MARKDOWN_OPTIONS[:extension] })
    blocks = []
    doc.each do |node|
      pos = node.source_position
      from = pos[:start_line] - 1
      to = pos[:end_line] - 1
      chunk = lines[from..to].to_a.join.rstrip
      blocks << chunk unless chunk.strip.empty?
    end
    blocks.empty? ? [source.strip] : blocks
  end
end
