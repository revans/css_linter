# frozen_string_literal: true

module CSSLinter
  module Cops
    module Structure
      # Skill: css-architecture. `@tokens` holds custom property declarations only; `@responsive` holds @media,
      # @container and @supports rules only. (Not checked in tokens.css, which has its own sections.)
      class SectionContent < Cop
        skip_kinds :legacy, :tokens

        RESPONSIVE_AT = %w[media container supports].freeze

        def on_stylesheet(sheet)
          FileAnatomy.top_level_items(sheet).each do |n|
            case processed_source.sections.section_of(n)
            when "tokens"
              add_offense(n, message: "@tokens holds custom property declarations only") unless tokens_only?(n)
            when "responsive"
              add_offense(n, message: "@responsive holds @media and @container rules only") unless n.at_rule_type? && n.children[2] && RESPONSIVE_AT.include?(n.children[0])
            end
          end
        end

        private

        def tokens_only?(node)
          node.rule_type? && node.children[1].children.reject(&:comment_type?).all? { |c| c.decl_type? && c.children[0].start_with?("--") }
        end
      end
    end
  end
end
