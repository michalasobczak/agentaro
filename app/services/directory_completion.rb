# Podpowiedzi podkatalogow dla pola "Katalog roboczy" (SPEC 004 G6).
# Zwraca wylacznie katalogi (bez plikow), jako sciezki bezwzgledne bez koncowego "/".
class DirectoryCompletion
  LIMIT = 50

  def initialize(query, limit: LIMIT)
    @query = query.to_s.strip
    @limit = limit
  end

  def call
    expanded = expand(@query.presence || "~/")
    return [] unless expanded&.start_with?("/")

    base, prefix = split(expanded)
    return [] unless File.directory?(base)

    show_hidden = prefix.start_with?(".")
    needle = prefix.downcase
    Dir.children(base)
       .select { |name| name.downcase.start_with?(needle) && (show_hidden || !name.start_with?(".")) }
       .select { |name| File.directory?(File.join(base, name)) }
       .sort_by(&:downcase)
       .first(@limit)
       .map { |name| File.join(base, name) }
  rescue SystemCallError
    []
  end

  private

  def expand(path)
    return path.sub(/\A~(?=\/|\z)/, Dir.home) if path.start_with?("~")
    path
  end

  # "/a/b/c" -> ["/a/b", "c"], "/a/b/" -> ["/a/b", ""]
  def split(path)
    return [path.chomp("/").presence || "/", ""] if path.end_with?("/")
    [File.dirname(path), File.basename(path)]
  end
end
