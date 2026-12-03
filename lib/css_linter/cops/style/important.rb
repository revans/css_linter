# frozen_string_literal: true

module CSSLinter
  module Cops
    module Style
      # Skill: css-architecture, "Modern CSS": `!important` lives in base.css only. A legacy file is counted too (the
      # old tool checked legacy files for plain values and !important only). Wording is the old tool's: the agents read it.
      #
      # No autocorrect: dropping `!important` changes which rule wins, so it is a decision, not a safe fix.
      class Important < Cop
        skip_kinds :base

        def on_decl(node)
          return unless node.important?

          suffix = processed_source.kind == :legacy ? "" : " outside base.css"
          add_offense(node.loc.important, message: "#{node.children[0]}: !important#{suffix}")
        end
      end
    end
  end
end
