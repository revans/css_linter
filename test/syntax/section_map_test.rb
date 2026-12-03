# frozen_string_literal: true

require_relative "../test_helper"

class SectionMapTest < Minitest::Test
  include SyntaxHelper

  CSS = <<~CSS
    /* header */
    .before {}
    /* @tokens */
    :root { --a: 1; }
    /* @component */
    .block { color: red; }
    .block__part { color: blue; }
    /* @states */
    .block[data-state="open"] { color: green; }
  CSS

  def test_marker_names_in_order
    assert_equal %w[tokens component states], parse(CSS).sections.names
  end

  def test_section_of_each_rule
    r = parse(CSS)
    got = r.ast.children.select(&:rule_type?).map { |rule| [rule.children[0].source, r.sections.section_of(rule)] }
    assert_equal [[".before", nil], [":root", "tokens"], [".block", "component"], [".block__part", "component"], [".block[data-state=\"open\"]", "states"]], got
  end

  def test_a_comment_that_is_not_exactly_a_marker_is_not_one
    assert_empty parse("/* @tokens and more */ /* tokens */ /* @Tokens */ /*@a1*/").sections.names
    assert_equal %w[tokens], parse("/*@tokens*/ /*  @tokens\n*/").sections.names.uniq
  end

  def test_markers_inside_blocks_are_recorded_with_their_depth
    r = parse("@media (x) { /* @states */ a {} }")
    assert_equal 1, r.sections.markers.first.depth
  end

  def test_works_after_multibyte_text
    r = parse(".a::before { content: \"→\" }\n/* @states */\n.b {}\n")
    rule = r.ast.children.select(&:rule_type?).last
    assert_equal "states", r.sections.section_of(rule)
  end
end
