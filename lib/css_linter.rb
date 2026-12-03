# frozen_string_literal: true

require "json"
require "set"
require_relative "css_linter/version"
require_relative "css_linter/offense"
require_relative "css_linter/corrector"
require_relative "css_linter/syntax"
require_relative "css_linter/file_kind"
require_relative "css_linter/registry"
require_relative "css_linter/cop"
require_relative "css_linter/processed_source"
require_relative "css_linter/selector_support"
require_relative "css_linter/file_anatomy"
require_relative "css_linter/project"
Dir[File.join(__dir__, "css_linter/cops/**/*.rb")].sort.each { |f| require f }
require_relative "css_linter/config"
require_relative "css_linter/directives"
require_relative "css_linter/commissioner"
require_relative "css_linter/formatters/agent"
require_relative "css_linter/runner"
require_relative "css_linter/baseline"
require_relative "css_linter/overlay"
require_relative "css_linter/manifest"
require_relative "css_linter/compat/design_system_check"
require_relative "css_linter/cli"

module CSSLinter
end
