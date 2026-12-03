# frozen_string_literal: true

require_relative "../test_helper"

# One source string and the expected s-expression per construct: NODES.md section 3 as executable documentation.
class ShapesTest < Minitest::Test
  include SyntaxHelper
  include TreeInvariants

  SHAPES = {
    "declaration" => ["a { color: red }",
                      '(stylesheet (rule (selector-list (selector (type-selector "a"))) (block (decl "color" (value (ident "red")) nil))))'],
    "important" => ["a { color: red !IMPORTANT; }",
                    '(stylesheet (rule (selector-list (selector (type-selector "a"))) (block (decl "color" (value (ident "red")) :important))))'],
    "important with spaces" => ["a { color: red ! important }",
                                '(stylesheet (rule (selector-list (selector (type-selector "a"))) (block (decl "color" (value (ident "red")) :important))))'],
    "property names are lowercased, custom properties are not" => ["a { COLOR: red; --Brand-X: 1 }",
                                                                  '(stylesheet (rule (selector-list (selector (type-selector "a"))) (block (decl "color" (value (ident "red")) nil) (decl "--Brand-X" (value (number 1)) nil))))'],
    "comment and section marker" => ["/* @tokens */\n/* plain */",
                                     '(stylesheet (comment " @tokens " "tokens") (comment " plain " nil))'],
    "class, combinator, selector list" => [".a > .b, .c .d {}",
                                           '(stylesheet (rule (selector-list (selector (class-selector "a") (combinator :child) (class-selector "b")) (selector (class-selector "c") (combinator :descendant) (class-selector "d"))) (block)))'],
    "bem names are kept as written" => [".Document-Drawer__header--Open {}",
                                        '(stylesheet (rule (selector-list (selector (class-selector "Document-Drawer__header--Open"))) (block)))'],
    "id, universal, attribute" => ['#main *[data-page="x"] {}',
                                   '(stylesheet (rule (selector-list (selector (id-selector "main") (combinator :descendant) (universal-selector) (attribute-selector "data-page" "=" "x" nil))) (block)))'],
    "attribute operators and modifier" => ['[a~="b" i] [c|=d] [e^="f"] [g$=h] [i*=j s] [k] {}',
                                           '(stylesheet (rule (selector-list (selector (attribute-selector "a" "~=" "b" "i") (combinator :descendant) (attribute-selector "c" "|=" "d" nil) (combinator :descendant) (attribute-selector "e" "^=" "f" nil) (combinator :descendant) (attribute-selector "g" "$=" "h" nil) (combinator :descendant) (attribute-selector "i" "*=" "j" "s") (combinator :descendant) (attribute-selector "k" nil nil nil))) (block)))'],
    "pseudo-class, pseudo-element, functional pseudo" => ["a:hover::before:not(.x, .y) {}",
                                                          '(stylesheet (rule (selector-list (selector (type-selector "a") (pseudo-class "hover" nil) (pseudo-element "before" nil) (pseudo-class "not" (selector-list (selector (class-selector "x")) (selector (class-selector "y")))))) (block)))'],
    "nth expression is kept as text" => ["li:nth-child(2n + 1) {}",
                                         '(stylesheet (rule (selector-list (selector (type-selector "li") (pseudo-class "nth-child" (nth-expr "2n + 1")))) (block)))'],
    "nesting: &:hover and & .x and > .y" => [".a { &:hover { x: y } & .b { x: y } > .c { x: y } }",
                                             '(stylesheet (rule (selector-list (selector (class-selector "a"))) (block (rule (selector-list (selector (nesting) (pseudo-class "hover" nil))) (block (decl "x" (value (ident "y")) nil))) (rule (selector-list (selector (nesting) (combinator :descendant) (class-selector "b"))) (block (decl "x" (value (ident "y")) nil))) (rule (selector-list (selector (combinator :child) (class-selector "c"))) (block (decl "x" (value (ident "y")) nil))))))'],
    "&__part is kept, as a type selector right after the nesting selector" => [".a { &__part { x: y } }",
                                                                              '(stylesheet (rule (selector-list (selector (class-selector "a"))) (block (rule (selector-list (selector (nesting) (type-selector "__part"))) (block (decl "x" (value (ident "y")) nil))))))'],
    "&-x likewise" => [".a { &-x { x: y } }",
                       '(stylesheet (rule (selector-list (selector (class-selector "a"))) (block (rule (selector-list (selector (nesting) (type-selector "-x"))) (block (decl "x" (value (ident "y")) nil))))))'],
    "&.x and &[a] stay valid compounds" => [".a { &.x {} &[a] {} }",
                                            '(stylesheet (rule (selector-list (selector (class-selector "a"))) (block (rule (selector-list (selector (nesting) (class-selector "x"))) (block)) (rule (selector-list (selector (nesting) (attribute-selector "a" nil nil nil))) (block)))))'],
    "@media with a range query" => ["@media (width >= 48rem) { a { b: c } }",
                                    '(stylesheet (at-rule "media" (value (paren (value (ident "width") (delim ">") (delim "=") (dimension 48 "rem")))) (block (rule (selector-list (selector (type-selector "a"))) (block (decl "b" (value (ident "c")) nil))))))'],
    "@media nested in a rule, beside declarations" => [".a { color: red; @media (min-width: 48rem) { color: blue } }",
                                                       '(stylesheet (rule (selector-list (selector (class-selector "a"))) (block (decl "color" (value (ident "red")) nil) (at-rule "media" (value (paren (value (ident "min-width") (delim ":") (dimension 48 "rem")))) (block (decl "color" (value (ident "blue")) nil))))))'],
    "@layer statement and block" => ["@layer base, components;\n@layer base { a { b: c } }",
                                     '(stylesheet (at-rule "layer" (value (ident "base") (delim ",") (ident "components")) nil) (at-rule "layer" (value (ident "base")) (block (rule (selector-list (selector (type-selector "a"))) (block (decl "b" (value (ident "c")) nil))))))'],
    "@container" => ["@container card (min-width: 20rem) { a { b: c } }",
                     '(stylesheet (at-rule "container" (value (ident "card") (paren (value (ident "min-width") (delim ":") (dimension 20 "rem")))) (block (rule (selector-list (selector (type-selector "a"))) (block (decl "b" (value (ident "c")) nil))))))'],
    "@import with url and layer()" => ['@import url("x.css") layer(base);',
                                       '(stylesheet (at-rule "import" (value (function "url" (value (string "x.css"))) (function "layer" (value (ident "base")))) nil))'],
    "@keyframes selectors" => ["@keyframes s { from { a: b } 50% { a: c } to { a: d } }",
                               '(stylesheet (at-rule "keyframes" (value (ident "s")) (block (rule (selector-list (selector (type-selector "from"))) (block (decl "a" (value (ident "b")) nil))) (rule (selector-list (selector (keyframe-selector "50%"))) (block (decl "a" (value (ident "c")) nil))) (rule (selector-list (selector (type-selector "to"))) (block (decl "a" (value (ident "d")) nil))))))'],
    "@font-face has declarations" => ["@font-face { font-family: X; src: url(x.woff2) format(\"woff2\"); }",
                                      '(stylesheet (at-rule "font-face" (value) (block (decl "font-family" (value (ident "X")) nil) (decl "src" (value (url "x.woff2") (function "format" (value (string "woff2")))) nil))))'],
    "values: var with fallback, calc, hex, percentage, string" => ["a { b: var(--x, 1rem) calc(1px + 2%) #19262b \"s\" }",
                                                                 '(stylesheet (rule (selector-list (selector (type-selector "a"))) (block (decl "b" (value (function "var" (value (ident "--x") (delim ",") (dimension 1 "rem"))) (function "calc" (value (dimension 1 "px") (delim "+") (percentage 2))) (hash-token "19262b" :unrestricted) (string "s")) nil))))'],
    "a hash starting with a letter is an id, with a digit unrestricted" => ["a { b: #fff #0f0 }",
                                                   '(stylesheet (rule (selector-list (selector (type-selector "a"))) (block (decl "b" (value (hash-token "fff" :id) (hash-token "0f0" :unrestricted)) nil))))'],
    "function and unit names are lowercased" => ["a { b: VAR(--X) 1PX }",
                                                 '(stylesheet (rule (selector-list (selector (type-selector "a"))) (block (decl "b" (value (function "var" (value (ident "--X"))) (dimension 1 "px")) nil))))'],
    "custom property value may hold a curly block" => ["a { --x: { b: c } }",
                                                       '(stylesheet (rule (selector-list (selector (type-selector "a"))) (block (decl "--x" (value (curly (value (ident "b") (delim ":") (ident "c")))) nil))))'],
    "empty custom property" => ["a { --x:; }",
                                '(stylesheet (rule (selector-list (selector (type-selector "a"))) (block (decl "--x" (value) nil))))'],
    "a semicolon inside a url or string does not end the declaration" => ["a { b: url(a;b) \"c;d\"; e: f }",
                                                                         '(stylesheet (rule (selector-list (selector (type-selector "a"))) (block (decl "b" (value (url "a;b") (string "c;d")) nil) (decl "e" (value (ident "f")) nil))))'],
    "string escapes are decoded" => ['a { content: "\\2192 x" }',
                                     "(stylesheet (rule (selector-list (selector (type-selector \"a\"))) (block (decl \"content\" (value (string \"→x\")) nil))))"]
  }.freeze

  SHAPES.each do |label, (css, expected)|
    define_method("test_shape_#{label.gsub(/\W+/, '_')}") do
      assert_equal expected, sexp(css), label
      assert_invariants(parse(css))
    end
  end

  def test_errors_and_recovery
    assert_equal '(stylesheet (rule (selector-list (selector (type-selector "a"))) (block (error :bad_declaration) (decl "b" (value (ident "c")) nil))))',
                 sexp("a { 12 oops; b: c }")
    assert_equal "(stylesheet (error :unexpected_close) (rule (selector-list (selector (type-selector \"a\"))) (block)))", sexp("} a {}")
    assert_equal "(stylesheet (error :bad_rule) (rule (selector-list (selector (type-selector \"b\"))) (block)))", sexp("a; b {}")
    assert_equal "(stylesheet (error :unclosed_comment))", sexp("/* open")
  end

  def test_unclosed_block_ends_at_the_end_of_file_with_an_error_child
    r = parse("a { b: c;\n")
    rule = r.ast.children[0]
    block = rule.children[1]
    assert_equal [:decl, :error], block.children.map(&:type)
    assert_equal :unclosed_block, block.children[1].children[0]
    assert_nil block.loc.end
    assert_equal 1, block.loc.begin.line
    assert_invariants(r)
  end

  def test_a_stray_paren_in_a_selector_becomes_an_invalid_part_not_an_exception
    r = parse("h3,\np) { color: red }")
    assert_equal 1, r.ast.each_descendant(:invalid_part).count
    assert_equal ")", r.ast.each_descendant(:invalid_part).first.source
  end

  def test_locations_decl_name_colon_important
    r = parse("a { margin : 0 !important; }")
    d = r.ast.each_descendant(:decl).first
    assert_equal "margin", d.loc.name.source
    assert_equal ":", d.loc.colon.source
    assert_equal "!important", d.loc.important.source
    assert_equal "margin : 0 !important", d.source
    assert_equal "0", d.children[1].source
  end

  def test_block_locations
    b = parse("a {  x: y }").ast.each_descendant(:block).first
    assert_equal "{", b.loc.begin.source
    assert_equal "}", b.loc.end.source
    assert_equal "{  x: y }", b.source
  end

  def test_node_patterns_run_on_real_trees
    extend RuboCop::AST::NodePattern::Macros
    matcher = RuboCop::AST::NodePattern.new("(decl $_ _ :important)")
    assert_equal "color", matcher.match(node_of("a { color: red !important }", :decl))
    assert_nil matcher.match(node_of("a { color: red }", :decl))
    joined = RuboCop::AST::NodePattern.new("(selector ... (nesting) {(type_selector _) (ident _)} ...)")
    assert joined.match(node_of(".a { &__part {} }", :rule).children[1].each_descendant(:selector).first)
    refute joined.match(node_of(".a { &:hover {} }", :rule).children[1].each_descendant(:selector).first)
    refute joined.match(node_of(".a { & .b {} }", :rule).children[1].each_descendant(:selector).first)
    breakpoint = RuboCop::AST::NodePattern.new('(at_rule "media" (value (paren (value (ident "width") (delim ">") (delim "=") (dimension {48 64} "rem")))) _)')
    assert breakpoint.match(node_of("@media (width >= 48rem) {}", :at_rule))
    refute breakpoint.match(node_of("@media (width >= 50rem) {}", :at_rule))
  end

  def test_predicates
    d = node_of("a { --x: 1; color: red !important }", :decl)
    assert d.custom_property?
    refute d.important?
    assert parse("a { color: red !important }").ast.each_descendant(:decl).first.important?
  end

  def test_empty_and_whitespace_only_files
    assert_equal "(stylesheet)", sexp("")
    assert_equal "(stylesheet)", sexp("  \n\t ")
    assert_invariants(parse(""))
  end
end
