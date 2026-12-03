# frozen_string_literal: true

module CSSLinter
  module Cops
    module Nesting
      # Skill: css-architecture. `&` joined straight to a name (`&__part`, `&--mod`, `&-x`) is Sass, not native
      # nesting: a browser drops the rule. `&:hover`, `&.x`, `&[a]`, `& .x` and `&::before` are fine.
      # One finding per rule, on the first selector that has it (as the old tool did).
      class AmpersandJoined < Cop
        skip_kinds :legacy
        include SelectorSupport

        def on_rule(rule)
          return if rule.each_ancestor(:at_rule).any? { |a| SKIP_BODIES.include?(a.children[0]) }

          selector_list_of(rule).children.each do |own|
            joined = joined_pair(own)
            next unless joined

            nesting, name = joined
            range = ::Parser::Source::Range.new(processed_source.buffer, nesting.loc.expression.begin_pos, name.loc.expression.end_pos)
            add_offense(range, anchor: rule, message: "#{own.source.strip[0, 40]}: `&` joined to a name is not valid native CSS and the browser drops the rule; write the selector flat (`.block__part`) or nest it as `& .block__part`")
            break
          end
        end

        private

        def joined_pair(selector)
          [selector, *selector.each_descendant(:selector)].each do |sel|
            sel.children.each_cons(2) do |a, b|
              return [a, b] if a.nesting_type? && b.type_selector_type?
            end
          end
          nil
        end
      end
    end
  end
end
