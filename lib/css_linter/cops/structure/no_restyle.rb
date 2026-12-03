# frozen_string_literal: true

module CSSLinter
  module Cops
    module Structure
      # Skill: css-architecture. A page or layout never restyles a component: a rule there that sets style
      # (a non-custom property) and names a component's block gives that component a token, a modifier or a state
      # instead.
      class NoRestyle < Cop
        applies_to :page, :layout
        include SelectorSupport

        def on_rule(rule)
          return unless declares_style?(rule)

          each_class(rule) do |name, node|
            m = Naming::Bem.parse(name)
            next unless m && project.component_blocks.include?(m[:block])

            add_offense(node, anchor: rule, message: ".#{name}: a #{processed_source.kind} sets a component's tokens and never restyles it; give the component a token, a modifier or a state")
          end
        end

        private

        def declares_style?(rule) = rule.children[1].children.any? { |c| c.decl_type? && !c.children[0].start_with?("--") }
      end
    end
  end
end
