# frozen_string_literal: true

module CSSLinter
  module Cops
    module Structure
      # Skill: css-architecture. A file outside the structure is legacy: it is counted, and checked only for plain
      # values and !important, until its styles move into a component. One finding per such file, saying why it is
      # legacy.
      class LegacyFile < Cop
        applies_to :legacy

        def investigate
          rel = processed_source.rel.to_s
          where = if project.unloaded?(rel) then "listed as unloaded"
                  elsif rel.start_with?("core/") && !rel.start_with?("core/layouts/") then "core is a closed list"
                  else "outside the structure"
                  end
          add_offense(file_start, message: "#{where}: it sits in the legacy layer until its styles move in")
        end
      end
    end
  end
end
