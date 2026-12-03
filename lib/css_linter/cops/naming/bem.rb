# frozen_string_literal: true

module CSSLinter
  module Cops
    module Naming
      # Skill: css-architecture. Every class is `block`, `block__element` or `block--modifier`: lowercase kebab
      # words, an element one level only, no underscores inside a word. base.css is exempt (it styles elements).
      class Bem < Cop
        skip_kinds :legacy, :base
        include SelectorSupport

        PATTERN = /\A(?<block>[a-z][a-z0-9]*(?:-[a-z0-9]+)*)(?:__(?<element>[a-z][a-z0-9]*(?:-[a-z0-9]+)*))?(?:--(?<modifier>[a-z][a-z0-9]*(?:-[a-z0-9]+)*))?\z/

        def self.parse(name) = PATTERN.match(name)

        def on_rule(rule)
          each_class(rule) do |name, node|
            next if self.class.parse(name)

            add_offense(node, anchor: rule, message: ".#{name} is not block, block__element or block--modifier (an element goes one level only; no uppercase or underscores)")
          end
        end
      end
    end
  end
end
