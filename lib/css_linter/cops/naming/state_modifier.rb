# frozen_string_literal: true

module CSSLinter
  module Cops
    module Naming
      # Skill: css-architecture. State lives in an attribute (a pseudo-class, then aria-*, then data-state), never
      # in a modifier such as `--active` or `--open`.
      class StateModifier < Cop
        skip_kinds :legacy
        include SelectorSupport

        WORDS = %w[active open opened closed disabled enabled selected expanded collapsed checked loading hidden current
                   focused hovered pressed invalid].to_set.freeze

        def on_rule(rule)
          each_class(rule) do |name, node|
            m = Bem.parse(name)
            next unless m && m[:modifier] && WORDS.include?(m[:modifier])

            add_offense(node, anchor: rule, message: ".#{name}: state is an attribute (a pseudo-class, then aria-*, then data-state), not a modifier")
          end
        end
      end
    end
  end
end
