# frozen_string_literal: true

module CSSLinter
  module Cops
    module Structure
      # Skill: component-spec. Each component file has a line in components.md at the design system root:
      # `name: purpose. Used in: pages. Not for: case.` One owner per block.
      class ComponentIndex < Cop
        applies_to :component

        def investigate
          name = FileAnatomy.name_of(processed_source.rel)
          return if project.index_blocks.include?(name)

          add_offense(file_start, message: "components.md has no line `#{name}: purpose. Used in: pages. Not for: case.`")
        end
      end
    end
  end
end
