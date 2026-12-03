# frozen_string_literal: true

module CSSLinter
  module Cops
    module Responsive
      # Skill: css-architecture. Two breakpoints only, mobile-first: `(width >= 48rem)` and `(width >= 64rem)`, or the
      # older spelling `(min-width: 48rem)` / `(min-width: 64rem)`. Any other condition on width or height in an
      # @media prelude is reported, one finding per condition. (@container is not checked, as in the old tool.)
      class Breakpoint < Cop
        skip_kinds :legacy
        ALLOWED = [48, 64].freeze

        def on_at_rule(node)
          return unless node.children[0] == "media"

          each_condition(node.children[1]) do |paren|
            inner = paren.children[0]
            next unless width_or_height?(inner)
            next if allowed?(inner.children)

            add_offense(paren, message: "(#{inner.source.strip}): the only breakpoints are (width >= 48rem) and (width >= 64rem), mobile-first")
          end
        end

        private

        # Every parenthesised group in the prelude, however deeply grouped with and/or/not.
        def each_condition(value, &block)
          value.children.each do |item|
            next unless item.paren_type?

            yield item
            each_condition(item.children[0], &block)
          end
        end

        def width_or_height?(inner)
          inner.children.any? { |i| i.ident_type? && i.children[0].downcase.match?(/\b(width|height)\b/) }
        end

        def allowed?(items)
          kinds = items.map(&:type)
          if kinds == %i[ident delim delim dimension] # width >= 48rem
            items[0].children[0].casecmp?("width") && items[1].children[0] == ">" && items[2].children[0] == "=" && breakpoint?(items[3])
          elsif kinds == %i[ident delim dimension] # min-width: 48rem
            items[0].children[0].casecmp?("min-width") && items[1].children[0] == ":" && breakpoint?(items[2])
          else
            false
          end
        end

        def breakpoint?(dim) = dim.children[1] == "rem" && ALLOWED.include?(dim.children[0])
      end
    end
  end
end
