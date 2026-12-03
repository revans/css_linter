# frozen_string_literal: true

module CSSLinter
  module Cops
    module Tokens
      # Skill: design-token-system. Who may declare a custom property, and to what.
      #   component file: only `--<file name>-*`.   forms.css: only `--form-*`.
      #   page or layout file: only a token a component declares, and only set to another token (`var()` or `calc()`
      #   with no literal in it).   base.css: none.
      # (tokens.css declares shared tokens: Tokens/Section checks those.)
      class Declaration < Cop
        applies_to :component, :forms, :page, :layout, :base
        include SelectorSupport

        def on_decl(node)
          prop = node.children[0]
          return unless prop.start_with?("--")
          return if node.each_ancestor(:at_rule).any? { |a| SKIP_BODIES.include?(a.children[0]) }

          kind = processed_source.kind
          case kind
          when :component, :forms
            prefix = kind == :forms ? "--form-" : "--#{FileAnatomy.name_of(processed_source.rel)}-"
            add_offense(node.loc.name, anchor: node, message: "#{prop}: a #{kind == :forms ? 'forms.css' : 'component'} token starts with #{prefix}") unless prop.start_with?(prefix)
          when :page, :layout
            unless project.component_declared.key?(prop)
              add_offense(node.loc.name, anchor: node, message: "#{prop}: a #{kind} may only set a token a component declares")
            end
            text = value_text(node)
            unless text.match?(/\A(var|calc)\(/) && PlainValue.literals(prop, node.children[1]).empty?
              add_offense(node.loc.name, anchor: node, message: "#{prop}: a #{kind} sets a component token only to another token, not #{text[0, 30]}")
            end
          when :base
            add_offense(node.loc.name, anchor: node, message: "#{prop}: base.css declares no custom properties")
          end
        end

        private

        # Everything after the colon, `!important` included (as the old tool read it).
        def value_text(node)
          buffer = processed_source.buffer
          ::Parser::Source::Range.new(buffer, node.loc.colon.end_pos, node.loc.expression.end_pos).source.strip
        end
      end
    end
  end
end
