# frozen_string_literal: true

require_relative "../test_helper"
require "timeout"
require "benchmark"

# NODES.md section 6: the parser never raises and never takes a long time, whatever it is given.
class RobustnessTest < Minitest::Test
  include SyntaxHelper
  include TreeInvariants

  LIMIT = 5.0 # seconds; the real numbers are far lower. This only catches quadratic or looping behaviour.

  def run_bounded(css)
    result = nil
    Timeout.timeout(LIMIT) { result = CSSLinter::Syntax.parse(css) }
    assert_lossless(result)
    result
  end

  PATHOLOGICAL = {
    "100,000 open braces" => -> { "{" * 100_000 },
    "100,000 unclosed comment starts" => -> { "/*" * 100_000 },
    "one 400 KB line of rules" => -> { "a{b:c}" * 65_000 },
    "an unclosed string" => -> { "a { b: \"" + "x" * 1_000_000 },
    "deep calc" => -> { "a { b: " + "calc(" * 100_000 + "1" + ")" * 100_000 + " }" },
    "100,000 open parens in a value" => -> { "a { b: " + "(" * 100_000 },
    "100,000 open brackets in a selector" => -> { "[" * 100_000 + "{}" },
    "10,000 selectors in one list" => -> { Array.new(10_000) { |i| ".c#{i}" }.join(",") + " {}" },
    "deep nesting of rules" => -> { ".a{" * 5_000 + "}" * 5_000 },
    "deep :not()" => -> { "a" + ":not(" * 50_000 + ")" * 50_000 + " {}" },
    "100,000 stray closers" => -> { "}" * 100_000 + ")" * 100_000 },
    "100,000 at-keywords" => -> { "@a " * 100_000 },
    "100,000 declarations without values" => -> { "a {" + "b:;" * 100_000 + "}" },
    "100,000 combinators" => -> { "a" + " > a" * 100_000 + " {}" },
    "NULs and invalid bytes" => -> { "\u0000\xFF".b * 100_000 }
  }.freeze

  PATHOLOGICAL.each do |label, build|
    define_method("test_pathological_#{label.gsub(/\W+/, '_')}") do
      css = build.call
      result = run_bounded(css)
      assert_sound(result) if css.bytesize < 300_000
    end
  end

  # Quadratic behaviour would make 4x the input cost 16x; linear costs 4x. Allow up to 9x for GC noise.
  def test_cost_grows_linearly_with_input_size
    shapes = {
      "rules" => ->(n) { "a{b:c}" * n },
      "declarations" => ->(n) { "a{" + "b:c;" * n + "}" },
      "selectors" => ->(n) { Array.new(n) { |i| ".c#{i}" }.join(",") + "{}" },
      "values" => ->(n) { "a{b:" + "f(1) " * n + "}" },
      "comments" => ->(n) { "/* x */" * n },
      "multibyte" => ->(n) { "a{content:\"→\"}" * n }
    }
    shapes.each do |label, build|
      small = build.call(4_000)
      big = build.call(16_000)
      CSSLinter::Syntax.parse(small) # warm up
      t1 = Benchmark.realtime { CSSLinter::Syntax.parse(small) }
      t2 = Benchmark.realtime { CSSLinter::Syntax.parse(big) }
      assert_operator t2, :<, [t1, 0.02].max * 9, "#{label}: 4x the input took #{(t2 / t1).round(1)}x the time"
    end
  end

  def test_nesting_beyond_the_depth_cap_becomes_an_error_node_not_a_stack_overflow
    r = run_bounded(".a{" * 1000 + "}" * 1000)
    assert r.ast.each_descendant(:error).any? { |e| e.children[0] == :too_deep }
  end

  def test_value_depth_cap
    r = run_bounded("a { b: " + "(" * 1000 + ")" * 1000 + " }")
    assert r.ast.each_descendant(:error).any? { |e| e.children[0] == :too_deep }
  end

  # Mutation fuzz over real shapes of CSS: delete a character, insert a structural one, or swap two lines.
  SEEDS = [
    ".card { color: red; padding: calc(var(--x) * 2) !important; &:hover { color: blue } &__part { a: b } }\n@media (width >= 48rem) { .a, .b > .c { d: e } }\n",
    "/* @tokens */\n:root { --space: 0.5rem; --x: { a: b } }\n@layer base, components;\n@keyframes s { from { a: b } 50% { a: c } }\n",
    "a[data-x=\"y\" i]:not(.a, .b)::before { content: \"→ é 😀\"; background: url(x.png) url(\"y.png\") }\n@container c (min-width: 20rem) { .x { y: z } }\n",
    "a {\r\n  b: \"→\" !important;\r\n  /* c */\r\n  &:hover { d: e }\r\n}\r\n"
  ].freeze
  INSERTS = ["{", "}", "(", ")", "\"", "'", "/", "*", ";", "\\", "[", "]", "@", "#", ":", "!", "\n", "é", "\u0000"].freeze

  def test_mutation_fuzz
    rng = Random.new(20_261_203)
    1500.times do |n|
      css = SEEDS[n % SEEDS.size].dup
      rng.rand(1..20).times do
        case rng.rand(3)
        when 0 then css.slice!(rng.rand(css.length), 1) unless css.empty?
        when 1 then css.insert(rng.rand(css.length + 1), INSERTS[rng.rand(INSERTS.size)])
        else
          lines = css.lines
          i = rng.rand(lines.size)
          j = rng.rand(lines.size)
          lines[i], lines[j] = lines[j], lines[i]
          css = lines.join
        end
      end
      result = run_bounded(css)
      assert_invariants(result)
    rescue Minitest::Assertion, StandardError => e
      flunk "fuzz case #{n} failed: #{e.class}: #{e.message}\ninput: #{css.inspect}"
    end
  end
end
