# frozen_string_literal: true

require_relative "../test_helper"

# Phase 1 gate: real stylesheets. Round-trip identity (I1), node soundness, coverage (I2) and zero error nodes.
# Looks in the Founder Row app and the agentic design team checked out beside this gem; override with
# CSS_LINTER_CORPUS="glob:glob". A corpus that is not on this machine is skipped, never silently passed.
class CorpusTest < Minitest::Test
  include SyntaxHelper
  include TreeInvariants

  ROOT = File.expand_path("../../..", __dir__)
  GLOBS = (ENV["CSS_LINTER_CORPUS"]&.split(":") ||
           ["#{ROOT}/founder-row/founder_row/app/assets/stylesheets/**/*.css", "#{ROOT}/agentic-teams/**/*.css"]).freeze

  # Real defects found by this parser in the corpus. Listed on purpose: a new entry here needs a reason.
  KNOWN_INVALID_PARTS = {
    "design_system/walkthrough/agent-run.css" => 1 # `h3,\np) { ... }` at line 417: a stray `)` in a selector
  }.freeze

  def files
    @files ||= GLOBS.flat_map { |g| Dir[g] }.reject { |f| f.include?("node_modules") }.sort
  end

  def test_corpus_present
    skip "no stylesheets found for #{GLOBS.inspect}" if files.empty?
    assert_operator files.size, :>=, 1
  end

  def test_every_stylesheet_round_trips_is_sound_covered_and_error_free
    skip "no stylesheets found" if files.empty?
    errors = []
    invalid = Hash.new(0)
    files.each do |f|
      result = CSSLinter::Syntax.parse(File.read(f), path: f)
      assert_invariants(result)
      result.ast.each_descendant(:error) { |e| errors << "#{f}:#{e.loc.line} #{e.children[0]}" }
      result.ast.each_descendant(:invalid_part) { invalid[f.split("stylesheets/").last] += 1 }
    end
    assert_empty errors, "error nodes in real stylesheets"
    unexpected = invalid.reject { |k, n| KNOWN_INVALID_PARTS[k] == n }
    assert_empty unexpected, "selector parts the parser could not read (new real defects, or a parser gap)"
  end

  def test_every_at_rule_prelude_is_a_value
    skip "no stylesheets found" if files.empty?
    files.each do |f|
      CSSLinter::Syntax.parse(File.read(f)).ast.each_descendant(:at_rule) do |a|
        assert a.children[1].value_type?, "#{f}: @#{a.children[0]} prelude is #{a.children[1].type}"
      end
    end
  end
end
