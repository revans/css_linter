# frozen_string_literal: true

require_relative "../test_helper"

# Behaviours later cops will lean on, each as a small fixture.
class BehaviourTest < Minitest::Test
  include SyntaxHelper
  include TreeInvariants

  def test_comments_between_declarations_are_nodes
    css = "a {\n  /* first */\n  b: c; /* trailing */\n  d: e;\n}\n"
    block = node_of(css, :block)
    assert_equal %i[comment decl comment decl], block.children.map(&:type)
    assert_equal [" first ", " trailing "], block.children.select(&:comment_type?).map { |c| c.children[0] }
    assert_invariants(parse(css))
  end

  def test_trailing_comment_after_a_statement_at_rule_is_kept
    css = "@import url(x.css) /* why */;\na {}\n"
    assert_equal %i[at_rule comment rule], parse(css).ast.children.map(&:type)
  end

  def test_empty_declarations_and_stray_semicolons_are_ignored
    assert_equal "(stylesheet (rule (selector-list (selector (type-selector \"a\"))) (block (decl \"b\" (value (ident \"c\")) nil))))", sexp("a { ; b: c;; ; }")
  end

  def test_important_in_the_middle_is_not_important
    d = node_of("a { b: c !important d }", :decl)
    assert_nil d.children[2]
    assert_equal %i[ident delim ident ident], d.children[1].children.map(&:type)
  end

  def test_important_without_a_semicolon_before_the_closing_brace
    assert node_of("a { b: c !important }", :decl).important?
  end

  def test_comment_between_selector_parts_does_not_change_the_structure
    assert_equal sexp("a b {}"), sexp("a /* x */ b {}")
  end

  def test_lines_and_columns_in_a_crlf_file
    css = "a {\r\n  b: c;\r\n  d: e !important;\r\n}\r\n"
    r = parse(css)
    assert_invariants(r)
    imp = r.ast.each_descendant(:decl).find(&:important?)
    assert_equal 3, imp.loc.line
    assert_equal 7, imp.loc.important.column # "  d: e " is 7 characters, 0-based
  end

  def test_class_names_with_escapes_and_unicode
    assert_equal ["a\\:b", "é", "→x"], parse(".a\\:b .é .→x {}").ast.each_descendant(:class_selector).map { |c| c.children[0] }
  end

  def test_uppercase_in_type_selectors_and_attributes_is_normalised_class_is_not
    r = parse("DIV.Card[DATA-X=Y] {}")
    assert_equal "div", r.ast.each_descendant(:type_selector).first.children[0]
    assert_equal "Card", r.ast.each_descendant(:class_selector).first.children[0]
    attr = r.ast.each_descendant(:attribute_selector).first
    assert_equal "data-x", attr.children[0]
    assert_equal "Y", attr.children[2]
  end

  def test_the_source_of_a_node_is_the_original_text
    css = ".a  >  .b { margin : 0  auto }"
    r = parse(css)
    assert_equal ".a  >  .b", r.ast.each_descendant(:selector).first.source
    assert_equal "0  auto", r.ast.each_descendant(:value).to_a.last.source
  end

  def test_media_inside_layer_and_nested_blocks
    css = "@layer components { @media (width >= 48rem) { .a { &:hover { b: c } } } }"
    assert_invariants(parse(css))
    assert_equal 4, parse(css).ast.each_descendant(:block).count # layer, media, .a, &:hover
  end

  def test_declaration_value_with_an_unbalanced_paren_swallows_the_rest_like_a_browser
    r = parse("a { b: c( ; d: e }\nf { g: h }")
    assert_invariants(r)
    assert_equal 1, r.ast.each_descendant(:rule).count # one rule only; the rest is inside the unclosed paren
    assert r.ast.each_descendant(:error).any? { |e| e.children[0] == :unclosed_block }
  end

  def test_parent_links_work_for_cops
    d = node_of("a { b: c }", :decl)
    assert_equal :block, d.parent.type
    assert_equal :rule, d.parent.parent.type
    assert_equal :stylesheet, d.parent.parent.parent.type
  end

  def test_nodes_are_frozen
    assert node_of("a { b: c }", :decl).frozen?
  end

  # The claims in NODES.md "What Phase 1 added or changed", one test each.
  def test_has_with_a_relative_selector_starts_with_a_combinator
    assert_equal '(stylesheet (rule (selector-list (selector (type-selector "a") (pseudo-class "has" (selector-list (selector (combinator :child) (class-selector "b")))))) (block)))',
                 sexp("a:has(> .b) {}")
  end

  def test_an_unrestricted_hash_is_not_an_id_selector
    assert_equal 1, parse("#0f0 {}").ast.each_descendant(:invalid_part).count
    assert_equal 1, parse("#fff {}").ast.each_descendant(:id_selector).count
  end

  def test_statement_at_rule_range_excludes_the_semicolon_and_decl_range_excludes_it_too
    r = parse("@import url(x.css); a { b: c; }")
    assert_equal "@import url(x.css)", r.ast.each_descendant(:at_rule).first.source
    assert_equal "b: c", r.ast.each_descendant(:decl).first.source
  end

  def test_rule_and_block_ranges_include_the_closing_brace
    r = parse("a { b: c }")
    assert_equal "a { b: c }", r.ast.each_descendant(:rule).first.source
    assert_equal "{ b: c }", r.ast.each_descendant(:block).first.source
  end

  def test_comments_inside_values_and_selectors_are_skipped_but_covered
    r = parse("a /* s */ b { c: 1 /* v */ 2 }")
    assert_empty r.ast.each_descendant(:comment).to_a
    assert_equal "1 /* v */ 2", r.ast.each_descendant(:value).to_a.last.source
    assert_invariants(r)
  end

  def test_cdo_cdc_and_unexpected_closers_are_errors_at_the_top_level
    assert_equal "(stylesheet (error :cdo_cdc) (error :cdo_cdc) (error :unexpected_close))", sexp("<!-- --> }")
  end

  def test_keyframe_selectors_only_inside_keyframes
    assert_equal 1, parse("@keyframes x { 50% { a: b } } 50% { a: b }").ast.each_descendant(:keyframe_selector).count
  end
end
