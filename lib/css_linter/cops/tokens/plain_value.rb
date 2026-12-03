# frozen_string_literal: true

module CSSLinter
  module Cops
    module Tokens
      # Skill: design-token-system. A rule body takes its colours, lengths, times and percentages from tokens, never
      # as literals. Ported from the old tool's `plain_values` (a regex over the value text) onto the value tree.
      #
      # Flagged, anywhere in a value (inside var() fallbacks and calc() too, not inside strings or url()):
      #   - a hex colour (#fff .. #rrggbbaa), and a colour function (rgb, rgba, hsl, hsla, hwb, lab, lch, oklab, oklch, color);
      #   - a non-zero length or time (12px, 0.5rem, 200ms);
      #   - a percentage other than 0% and 100%, except in transform-like properties, or when the value uses color-mix();
      #   - a bare number for z-index, font-weight, line-height, opacity (0, and 1 for opacity, are fine);
      #   - a named colour (red) at the top level of a colour property (not inside a function).
      # Each distinct text is reported once per declaration, like the old tool, so counts stay comparable.
      #
      # Where it runs (the old tool's rules): every declaration of a legacy file; in other files every ordinary
      # declaration; a custom property only in a component or forms file and not under `@tokens`; never inside
      # @font-face, @property, @page or @counter-style; and not `color-scheme` in tokens.css.
      class PlainValue < Cop
        SKIP_BODIES = %w[font-face property page counter-style].freeze
        COLOUR_FUNCTIONS = %w[rgb rgba hsl hsla hwb lab lch oklab oklch color].freeze
        LENGTH_UNITS = %w[px rem em ex ch vw vh vmin vmax dvw dvh svw svh lvw lvh cqw cqh cqi cqb cqmin cqmax cm mm in pt pc lh rlh
                          cap ic rex rch rcap ric].freeze
        TIME_UNITS = %w[ms s].freeze
        UNITLESS_FLAGGED = %w[z-index font-weight line-height opacity].freeze
        PERCENT_EXEMPT = /\A(transform|translate|rotate|scale|transform-origin|background-position(-[xy])?|object-position|clip-path|mask-position|perspective-origin|offset-position)\z/
        COLOUR_PROPERTIES = /\A(color|background(-color)?|border(-[a-z]+)*-color|border(-(top|right|bottom|left|block|inline)(-(start|end))?)?|outline(-color)?|fill|stroke|box-shadow|text-shadow|caret-color|accent-color|text-decoration(-color)?|column-rule(-color)?|scrollbar-color)\z/
        NAMED_COLOURS = %w[aliceblue antiquewhite aqua aquamarine azure beige bisque black blanchedalmond blue blueviolet brown burlywood
          cadetblue chartreuse chocolate coral cornflowerblue cornsilk crimson cyan darkblue darkcyan darkgoldenrod darkgray darkgreen
          darkgrey darkkhaki darkmagenta darkolivegreen darkorange darkorchid darkred darksalmon darkseagreen darkslateblue darkslategray
          darkslategrey darkturquoise darkviolet deeppink deepskyblue dimgray dimgrey dodgerblue firebrick floralwhite forestgreen fuchsia
          gainsboro ghostwhite gold goldenrod gray green greenyellow grey honeydew hotpink indianred indigo ivory khaki lavender
          lavenderblush lawngreen lemonchiffon lightblue lightcoral lightcyan lightgoldenrodyellow lightgray lightgreen lightgrey lightpink
          lightsalmon lightseagreen lightskyblue lightslategray lightslategrey lightsteelblue lightyellow lime limegreen linen magenta
          maroon mediumaquamarine mediumblue mediumorchid mediumpurple mediumseagreen mediumslateblue mediumspringgreen mediumturquoise
          mediumvioletred midnightblue mintcream mistyrose moccasin navajowhite navy oldlace olive olivedrab orange orangered orchid
          palegoldenrod palegreen paleturquoise palevioletred papayawhip peachpuff peru pink plum powderblue purple rebeccapurple red
          rosybrown royalblue saddlebrown salmon sandybrown seagreen seashell sienna silver skyblue slateblue slategray slategrey snow
          springgreen steelblue tan teal thistle tomato turquoise violet wheat white whitesmoke yellow yellowgreen].to_set.freeze

        # The distinct literals in a declaration's value, as texts. Other cops ask "is this value free of literals?".
        def self.literals(prop, value)
          out = []
          new(nil, nil).send(:scan, prop, value) { |text, _| out << text }
          out.uniq
        end

        def on_decl(node)
          return if inside_skipped_body?(node)
          return unless checked?(node)

          prop = node.children[0]
          seen = {}
          scan(prop, node.children[1]) do |text, found_node|
            next if seen[text]
            seen[text] = true
            add_offense(found_node, message: "#{node.loc.name.source}: #{text}", anchor: node)
          end
        end

        private

        def checked?(node)
          kind = processed_source.kind
          return true if kind == :legacy

          prop = node.children[0]
          if prop.start_with?("--")
            (kind == :component || kind == :forms) && processed_source.sections.section_of(node) != "tokens"
          else
            !(kind == :tokens && prop == "color-scheme")
          end
        end

        def inside_skipped_body?(node)
          node.each_ancestor(:at_rule).any? { |a| SKIP_BODIES.include?(a.children[0]) }
        end

        # Yields [text, node] for each literal found, in source order.
        def scan(prop, value)
          in_mix = value.each_descendant(:function).any? { |f| f.children[0] == "color-mix" }
          value.each_descendant do |n|
            case n.type
            when :hash_token
              yield "##{n.children[0]}", n if n.children[0].match?(/\A\h{3,8}\z/)
            when :function
              yield n.source, n if COLOUR_FUNCTIONS.include?(n.children[0])
            when :dimension
              num, unit = n.children
              yield n.source, n if !num.zero? && (LENGTH_UNITS.include?(unit) || TIME_UNITS.include?(unit))
            when :percentage
              num = n.children[0]
              yield n.source, n unless num.zero? || num == 100 || in_mix || prop.match?(PERCENT_EXEMPT)
            end
          end
          if UNITLESS_FLAGGED.include?(prop) && value.children.size == 1 && value.children[0].number_type?
            n = value.children[0]
            num = n.children[0]
            yield n.source, n unless num.zero? || (prop == "opacity" && num == 1)
          end
          named_colours(value) { |word, node| yield word, node } if prop.match?(COLOUR_PROPERTIES)
        end

        # Words of the identifiers that are not inside a function: `border: 1px solid red` finds `red`, `var(--x, red)` does not.
        def named_colours(value, &block)
          value.children.each do |item|
            case item.type
            when :ident
              item.children[0].downcase.scan(/[a-z]+/).each { |w| yield w, item if NAMED_COLOURS.include?(w) }
            when :paren, :bracket, :curly
              named_colours(item.children[0], &block)
            end
          end
        end
      end
    end
  end
end
