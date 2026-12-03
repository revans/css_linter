# frozen_string_literal: true

module CSSLinter
  module Cops
    module Structure
      # Skill: css-architecture. A stylesheet is named in lowercase kebab-case (`data-table.css`). A page file may
      # also use underscores, because it is named after a Rails controller or view.
      class StylesheetName < Cop
        skip_kinds :legacy

        def investigate
          name = FileAnatomy.name_of(processed_source.rel)
          pattern = processed_source.kind == :page ? /\A[a-z][a-z0-9_-]*\z/ : /\A[a-z][a-z0-9]*(-[a-z0-9]+)*\z/
          add_offense(file_start, message: "#{name}.css is not lowercase kebab-case") unless name.match?(pattern)
        end
      end
    end
  end
end
