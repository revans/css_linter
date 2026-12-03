# frozen_string_literal: true

module CSSLinter
  module Cops
    module Naming
      # Skill: css-architecture. No abbreviated words in a class name (`btn`, `msg`, `bg`...). A project adds its
      # own with `AdditionalWords`. A one-letter first word in a hyphenated block (`x-card`) counts too.
      class Abbreviation < Cop
        skip_kinds :legacy
        include SelectorSupport

        WORDS = %w[btn btns org orgs wf ref msg img ctrl mgr tbl hdr ftr bg fg dlg pnl lbl cfg tmpl].freeze

        def on_rule(rule)
          each_class(rule) do |name, node|
            m = Bem.parse(name)
            next unless m

            found = name.split(/__|--/).flat_map { |p| p.split("-") }.select { |w| words.include?(w) }
            first = m[:block].split("-").first
            found << "#{first} (a one-letter prefix)" if first.length == 1 && m[:block].include?("-")
            next if found.empty?

            add_offense(node, anchor: rule, message: ".#{name}: no abbreviated words (#{found.uniq.join(', ')})")
          end
        end

        private

        def words = @words ||= (Array(cop_config["Words"] || WORDS) + Array(cop_config["AdditionalWords"])).to_set
      end
    end
  end
end
