# frozen_string_literal: true

module CSSLinter
  module Cops
    module Tokens
      # Skill: design-token-system. `var(--x)` with no fallback needs `--x` declared somewhere in the system. A
      # fallback (`var(--x, 1rem)`) excuses it. Looked up in every file, legacy ones included.
      class Undefined < Cop
        skip_kinds :legacy
        include SelectorSupport

        def on_decl(node)
          return if node.each_ancestor(:at_rule).any? { |a| SKIP_BODIES.include?(a.children[0]) }

          node.children[1].each_descendant(:function) do |fn|
            next unless fn.children[0] == "var"

            args = fn.children[1].children
            next unless args.size == 1 && args[0].ident_type? && args[0].children[0].start_with?("--")

            ref = args[0].children[0]
            add_offense(fn, anchor: node, message: "#{ref} is used here and declared nowhere") unless project.declared_anywhere.key?(ref)
          end
        end
      end
    end
  end
end
