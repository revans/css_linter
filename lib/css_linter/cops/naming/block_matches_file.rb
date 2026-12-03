# frozen_string_literal: true

module CSSLinter
  module Cops
    module Naming
      # Skill: css-architecture. A component file styles one block, the one named like the file
      # (`card.css` styles `.card`, `.card__title`). forms.css classes start with `form`.
      class BlockMatchesFile < Cop
        applies_to :component, :forms
        include SelectorSupport

        def on_rule(rule)
          kind = processed_source.kind
          file_block = File.basename(processed_source.rel.to_s, ".css")
          each_class(rule) do |name, node|
            m = Bem.parse(name)
            next unless m

            if kind == :forms
              next if m[:block] == "form" || m[:block].start_with?("form-")

              add_offense(node, anchor: rule, message: ".#{name}: classes in forms.css start with `form`")
            elsif m[:block] != file_block
              add_offense(node, anchor: rule, message: ".#{name}: this file styles the block `#{file_block}`, and `#{m[:block]}` is another block")
            end
          end
        end
      end
    end
  end
end
