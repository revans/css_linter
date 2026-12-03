# frozen_string_literal: true

module CSSLinter
  # Which part of the design system a stylesheet is, from its path under the root. Same table as the old
  # bin/design-system-check `kind_for`, read from docs/design-system-tools.md.
  module FileKind
    ALL = %i[tokens base forms layout component page legacy].freeze
    GLOB = File::FNM_PATHNAME | File::FNM_EXTGLOB

    # rel: path relative to the root, with "/" separators. legacy_globs: the config's `legacy` list.
    def self.for(rel, legacy_globs = [])
      return :legacy if legacy_globs.any? { |g| File.fnmatch?(g, rel, GLOB) }

      case rel
      when "core/tokens.css" then :tokens
      when "core/base.css" then :base
      when "core/forms.css" then :forms
      when %r{\Acore/layouts/[^/]+\.css\z} then :layout
      when %r{\Acomponents/[^/]+\.css\z} then :component
      when %r{\Apages/[^/]+\.css\z} then :page
      else :legacy
      end
    end
  end
end
