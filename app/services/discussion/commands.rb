module Discussion
  # SPEC 010: channel commands - one list used by the parser, the "/" menu and the README.
  module Commands
    Command = Struct.new(:name, :args, :target, keyword_init: true)

    LIST = [
      { name: "stop", aliases: [], hint: "",
        description: "Stop the discussion; nobody speaks until you write again." },
      { name: "conclude", aliases: %w[decide final], hint: "[@writer] [focus]",
        description: "Wrap up: one closing statement each, then a Conclusion with the decision." },
      { name: "vote", aliases: [], hint: "[question]",
        description: "Everyone proposes a solution (A, B, C…), then everyone votes." }
    ].freeze

    module_function

    def names = LIST.flat_map { |c| [c[:name], *c[:aliases]] }

    def menu
      LIST.map { |c| c.merge(label: "/#{c[:name]}", aliases: c[:aliases].map { |a| "/#{a}" }) }
    end

    # nil = an ordinary message. Raises Invalid for an unknown /command.
    # "@all stop" stops; "@all <question>" makes everyone answer once (decision 1).
    def parse(content, channel)
      text = content.to_s.strip
      if (m = text.match(/\A@all\b[\s,:]*(.*)\z/im))
        rest = m[1].strip
        return Command.new(name: "stop", args: "") if rest.match?(/\Astop\W*\z/i)
        return Command.new(name: "all", args: rest)
      end
      m = text.match(%r{\A/([a-z][a-z-]*)(?:\s+(.*))?\z}im) or return nil
      word = m[1].downcase
      spec = LIST.find { |c| c[:name] == word || c[:aliases].include?(word) }
      raise ConversationTurn::Invalid, "Unknown command /#{word}. Commands: #{LIST.map { |c| "/#{c[:name]}" }.join(', ')}" unless spec
      args = m[2].to_s.strip
      target = nil
      if spec[:name] == "conclude" && (h = args.match(/\A@([a-z][\w-]*)\s*/i))
        target = channel.participants.find { |p| p.handle == h[1].downcase }&.provider_key
        args = h.post_match.strip if target
      end
      Command.new(name: spec[:name], args: args, target: target)
    end
  end
end
