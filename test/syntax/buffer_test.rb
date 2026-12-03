# frozen_string_literal: true

require_relative "../test_helper"
require "benchmark"

class BufferTest < Minitest::Test
  include SyntaxHelper
  include TreeInvariants

  def test_crlf_text_is_kept_byte_for_byte
    css = "a {\r\n  b: c;\r\n  d: \"→\" !important;\r\n}\r\n"
    r = parse(css)
    assert_equal css, r.buffer.source
    assert_equal css.length, r.ast.loc.expression.size
    assert_invariants(r)
  end

  def test_ranges_after_several_crlf_lines_still_point_at_the_right_text
    css = "a {\r\n  b: c;\r\n  d: e !important;\r\n  f: g;\r\n}\r\n"
    r = parse(css)
    imp = r.ast.each_descendant(:decl).find(&:important?)
    assert_equal "!important", imp.loc.important.source
    assert_equal 3, imp.loc.important.line
    assert_equal "f: g", r.ast.each_descendant(:decl).to_a.last.source
  end

  def test_autocorrect_keeps_crlf
    css = "a {\r\n  b: c !important;\r\n}\r\n"
    r = parse(css)
    imp = r.ast.each_descendant(:decl).first.loc.important
    corrector = RuboCop::Cop::Corrector.new(r.buffer)
    corrector.remove(imp)
    assert_equal "a {\r\n  b: c ;\r\n}\r\n", corrector.rewrite
  end

  def test_the_buffer_is_still_immutable_and_slices_multibyte_text_by_character
    r = parse("a { content: \"→→\" }")
    assert_raises(ArgumentError) { r.buffer.raw_source = "x" }
    assert_equal "→→", r.ast.each_descendant(:string).first.source[1..2]
  end

  # The replacement must return exactly what Parser::Source::Buffer computes.
  def test_line_begins_match_the_parent_implementation
    rng = Random.new(7)
    pieces = ["a", "\n", "\r\n", "→", "é", "😀", " ", "{", "\n\n"]
    200.times do
      text = Array.new(rng.rand(0..80)) { pieces[rng.rand(pieces.size)] }.join
      ours = CSSLinter::Syntax::Buffer.new("x", source: text)
      theirs = ::Parser::Source::Buffer.new("x", source: text.gsub("\r\n", "\n")) # the parent normalises; compare on LF text
      lf = CSSLinter::Syntax::Buffer.new("x", source: text.gsub("\r\n", "\n"))
      assert_equal theirs.send(:line_begins), lf.send(:line_begins), text.inspect
      assert_equal ours.send(:line_begins).size, theirs.send(:line_begins).size, "CRLF keeps one entry per line"
    end
  end

  def test_first_line_lookup_is_fast_on_a_large_multibyte_file
    css = "a{content:\"→\"}\n" * 64_000 # about 1 MB; the parent implementation needs ~25 s here
    r = CSSLinter::Syntax.parse(css)
    t = Benchmark.realtime { assert_equal 64_000, r.ast.each_descendant(:decl).to_a.last.loc.line }
    assert_operator t, :<, 1.0
  end
end
