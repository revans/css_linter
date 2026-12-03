# frozen_string_literal: true

module CSSLinter
  module Cops
    module Structure
      # Skill: css-architecture. Every top-level rule or at-rule sits after a section marker. (tokens.css has a
      # contents comment first and is not checked for this.)
      class RuleOutsideSection < Cop
        skip_kinds :legacy, :tokens

        def on_stylesheet(sheet)
          FileAnatomy.top_level_items(sheet).each do |n|
            next if processed_source.sections.section_of(n)

            add_offense(n, message: "rule before the first section marker")
          end
        end
      end
    end
  end
end
