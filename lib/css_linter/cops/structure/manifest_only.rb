# frozen_string_literal: true

module CSSLinter
  module Cops
    module Structure
      # Skill: css-architecture. `@layer` and `@import` are written in the manifest (application.css or index.css)
      # only, never in a stylesheet of the system. The manifest sits outside the root, so it is never checked here.
      # Legacy files are not checked for this (the old tool checks them for plain values and !important only).
      class ManifestOnly < Cop
        skip_kinds :legacy
        WATCHED = %w[layer import].freeze

        def on_at_rule(node)
          name = node.children[0]
          return unless WATCHED.include?(name)

          start = node.loc.expression.begin_pos
          keyword = ::Parser::Source::Range.new(processed_source.buffer, start, start + 1 + name.length)
          add_offense(keyword, message: "@#{name} is written in the manifest only")
        end
      end
    end
  end
end
