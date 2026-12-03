# frozen_string_literal: true

require_relative "lib/css_linter/version"

Gem::Specification.new do |spec|
  spec.name = "css_linter"
  spec.version = CSSLinter::VERSION
  spec.summary = "A CSS linter built on RuboCop's engine, enforcing a design system's file structure."
  spec.description = "Parses CSS into a RuboCop::AST tree and runs cops over it, with RuboCop's config loading, node patterns, " \
                     "correctors and formatters. Ships the design team's design-system check (baseline, ratchet, overlay) " \
                     "and manifest tool as executables."
  spec.license = "MIT"
  spec.homepage = "https://github.com/revans/css_linter"
  spec.authors = ["Robert Evans"]
  spec.required_ruby_version = ">= 3.4"

  spec.files = Dir["lib/**/*.rb", "config/**/*.yml", "exe/*", "README.md", "LICENSE.txt"]
  spec.bindir = "exe"
  spec.executables = %w[css_linter design-system-check design-system-manifest]
  spec.require_paths = ["lib"]

  spec.add_dependency "rubocop", ">= 1.90", "< 2"
  spec.add_dependency "rubocop-ast", ">= 1.50", "< 2"
  spec.add_dependency "parser", ">= 3.3", "< 4"
  spec.metadata["rubygems_mfa_required"] = "true"
end
