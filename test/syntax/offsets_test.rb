# frozen_string_literal: true

require_relative "../test_helper"

class OffsetsTest < Minitest::Test
  include SyntaxHelper
  include TreeInvariants

  CSS = ".a::before { content: \"→→é\"; }\n.b { margin: 0px !important; }\n"

  def test_important_range_is_exact_after_multibyte_characters
    r = parse(CSS)
    imp = r.ast.each_descendant(:decl).find(&:important?).loc.important
    assert_equal "!important", imp.source
    assert_equal 2, imp.line
    assert_equal CSS.lines[1].index("!important"), imp.column
  end

  def test_autocorrect_removes_exactly_the_important_text
    r = parse(CSS)
    imp = r.ast.each_descendant(:decl).find(&:important?).loc.important
    corrector = RuboCop::Cop::Corrector.new(r.buffer)
    corrector.remove(imp)
    assert_equal ".b { margin: 0px ; }\n", corrector.rewrite.lines[1]
  end

  def test_every_node_source_matches_the_bytes_it_covers
    r = parse(CSS + "/* ✓ ✕ 😀 e\u0301 */\n.c { content: \"😀\"; color: red }\n")
    assert_invariants(r)
    r.ast.each_descendant(:decl) { |d| assert_includes r.text, d.source }
    assert_equal "😀", r.ast.each_descendant(:string).to_a.last.children[0]
  end

  def test_ascii_files_build_no_map
    assert parse("a { b: c }").offsets.ascii?
    refute parse(CSS).offsets.ascii?
  end

  def test_offset_map_is_right_at_every_character_boundary
    text = "a{content:\"→→é\";b:\"😀\"}\nc{d:e}\n"
    map = CSSLinter::Syntax::OffsetMap.new(text.b)
    (0..text.bytesize).each do |b|
      next unless text.byteslice(0, b).valid_encoding?
      assert_equal text.byteslice(0, b).length, map.char_of(b), "byte #{b}"
    end
  end

  def test_invalid_utf8_is_scrubbed_and_reported_not_raised
    r = CSSLinter::Syntax.parse("a { b: \"\xFF\" }")
    assert r.scrubbed
    assert_equal :rule, r.ast.children[0].type
    assert_invariants(r)
  end
end
