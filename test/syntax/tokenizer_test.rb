# frozen_string_literal: true

require_relative "../test_helper"

class TokenizerTest < Minitest::Test
  include TreeInvariants
  include SyntaxHelper
  K = CSSLinter::Syntax::K

  def kinds(css)
    t = CSSLinter::Syntax::Tokenizer.tokenize(css)
    (0...t.size).map { |i| [K::NAMES[t.kind(i)], t.text(i)] }
  end

  def test_kinds_and_texts
    assert_equal [["IDENT", "a"], ["LCURLY", "{"], ["IDENT", "color"], ["COLON", ":"], ["IDENT", "red"], ["SEMICOLON", ";"], ["RCURLY", "}"], ["EOF", ""]],
                 kinds("a{color:red;}")
  end

  def test_numbers_dimensions_percentages
    assert_equal [["DIMENSION", "-1.5e2px"], ["WS", " "], ["PERCENTAGE", "50%"], ["WS", " "], ["NUMBER", "+.5"], ["EOF", ""]], kinds("-1.5e2px 50% +.5")
    assert_equal [["NUMBER", "1"], ["NUMBER", "-2"], ["EOF", ""]], kinds("1-2")
    assert_equal [["DIMENSION", "1em"], ["EOF", ""]], kinds("1em")
    assert_equal [["NUMBER", "1e3"], ["EOF", ""]], kinds("1e3")
  end

  def test_url_with_and_without_quotes
    assert_equal "URL", kinds("url(x.png)")[0][0]
    assert_equal [["FUNCTION", "url("], ["STRING", "\"q\""], ["RPAREN", ")"], ["EOF", ""]], kinds('url("q")')
    assert_equal "BAD_URL", kinds("url(a b)")[0][0]
  end

  def test_a_url_with_a_quoted_argument_keeps_its_parenthesis_inside_the_function_token
    # Regression: the "(" used to become its own token, leaving the FUNCTION unmatched and the rest of the file swallowed.
    assert_empty parse(%(a { background: url("x.svg"); } b { c: d }\n)).ast.each_descendant(:error).to_a
  end

  def test_strings
    assert_equal "STRING", kinds(%("a\\"b"))[0][0]
    assert_equal [["BAD_STRING", "\"never"], ["WS", "\n"], ["IDENT", "b"], ["EOF", ""]], kinds("\"never\nb")
    assert_equal [["STRING", "\"abc"], ["EOF", ""]], kinds("\"abc")
  end

  def test_comments
    assert_equal [["COMMENT", "/* x */"], ["EOF", ""]], kinds("/* x */")
    assert_equal [["COMMENT", "/* open"], ["EOF", ""]], kinds("/* open")
    assert_equal [["COMMENT", "/*/"], ["EOF", ""]], kinds("/*/") # "/*" then "/": unclosed
  end

  def test_at_keywords_hashes_and_delims
    assert_equal [["AT_KEYWORD", "@media"], ["EOF", ""]], kinds("@media")
    assert_equal [["DELIM", "@"], ["DELIM", "."], ["EOF", ""]], kinds("@.")
    assert_equal [["HASH", "#fff"], ["DELIM", "#"], ["EOF", ""]], kinds("#fff#")
    assert_equal [["CDO", "<!--"], ["CDC", "-->"], ["EOF", ""]], kinds("<!---->")
  end

  def test_bom_is_whitespace_and_keeps_every_byte
    r = parse("﻿a { b: c }")
    assert_lossless(r)
    assert_equal :rule, r.ast.children[0].type
  end

  def test_never_loses_a_byte_and_always_advances_on_any_input
    rng = Random.new(1)
    alphabet = ["a", "\\", "\"", "'", "/", "*", "(", ")", "{", "}", ";", ":", "#", "@", "-", "+", ".", "1", "e", "%", " ", "\n", "\r\n", "é", "→", "\u0000", "\xFF".b, "url(", "<!--", "-->", "!"]
    300.times do
      css = Array.new(rng.rand(0..60)) { alphabet[rng.rand(alphabet.size)] }.map { |s| s.dup.force_encoding(Encoding::BINARY) }.join
      assert_lossless(CSSLinter::Syntax.parse(css))
    end
  end
end
