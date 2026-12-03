# frozen_string_literal: true

module CSSLinter
  module Cops
    module Tokens
      # Skill: design-token-system. In tokens.css a custom property sits under the section named for its first word:
      # `--space-4` under `@space`, `--breakpoint-md` under `@breakpoints`. The first word is one of the known
      # categories.
      class Section < Cop
        applies_to :tokens
        include SelectorSupport

        def on_decl(node)
          prop = node.children[0]
          return unless prop.start_with?("--")
          return if node.each_ancestor(:at_rule).any? { |a| SKIP_BODIES.include?(a.children[0]) }

          category = prop[/\A--([a-z]+)/, 1]
          if (section = FileAnatomy::TOKEN_CATEGORY[category])
            actual = processed_source.sections.section_of(node)
            add_offense(node.loc.name, anchor: node, message: "#{prop} belongs under @#{section}, not @#{actual || 'nothing'}") unless actual == section
          else
            add_offense(node.loc.name, anchor: node, message: "#{prop}: the first word of a shared token is one of #{FileAnatomy::TOKEN_CATEGORY.keys.join(', ')}")
          end
        end
      end
    end
  end
end
