# frozen_string_literal: true

require_relative "../test_helper"

class LintSyntaxTest < Minitest::Test
  include CopTesting
  Cop = CSSLinter::Cops::Lint::Syntax

  def test_unclosed_block_is_reported_at_the_opening_brace
    expect_offense(Cop, <<~CSS)
      .a { b: c;
         ^ Lint/Syntax: unclosed `{`: the block runs to the end of the file
    CSS
  end

  def test_stray_closing_brace
    expect_offense(Cop, <<~CSS)
      } .a { b: c }
      ^ Lint/Syntax: stray `}` with no opening `{`
    CSS
  end

  def test_unclosed_comment
    out, = run_cop(Cop, "a {}\n/* never closed\n")
    assert_equal ["Lint/Syntax: unclosed comment: it swallows the rest of the file"], out.map(&:message)
    assert_equal 2, out.first.line
  end

  def test_stray_paren_in_a_selector
    expect_offense(Cop, <<~CSS)
      h3,
      p) { color: red }
       ^ Lint/Syntax: `)` cannot be part of a selector: a browser drops the whole rule
    CSS
  end

  def test_valid_css_is_clean
    expect_no_offenses(Cop, ".a { &:hover { b: url(\"x\") } }\n@media (width >= 48rem) { .b { c: d } }\n")
  end
end
