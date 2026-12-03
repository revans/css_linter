# frozen_string_literal: true

module CSSLinter
  module Cops
    module Structure
      # Skill: css-architecture. Every top-level rule in a page file sits under `[data-page="<file name>"]`
      # (optionally on `body`, `html` or `:root`). One finding per rule, on the first selector that does not.
      class PageRoot < Cop
        applies_to :page
        include SelectorSupport

        def on_rule(rule)
          return unless top_level_rule?(rule) && checkable_rule?(rule) && !in_keyframes?(rule)

          name = File.basename(processed_source.rel.to_s, ".css")
          root = /\A(?:body|:root|html)?\[data-page=["']#{Regexp.escape(name)}["']\]/
          selector_list_of(rule).children.each do |sel|
            text = sel.source.strip
            next if text.match?(root)

            add_offense(sel, anchor: rule, message: "#{text[0, 50]}: every rule in a page file sits under [data-page=\"#{name}\"]")
            break
          end
        end
      end
    end
  end
end
