# frozen_string_literal: true

require_relative "../test_helper"

class StyleImportantTest < Minitest::Test
  include CopTesting
  Cop = CSSLinter::Cops::Style::Important

  def test_reports_important_with_the_old_tools_wording
    expect_offense(Cop, <<~CSS, kind: :component)
      .card { color: red !important; }
                         ^^^^^^^^^^ Style/Important: color: !important outside base.css
    CSS
  end

  def test_reports_each_declaration_on_its_own_line_and_column
    expect_offense(Cop, <<~CSS, kind: :page)
      .a {
        margin: 0 !important;
                  ^^^^^^^^^^ Style/Important: margin: !important outside base.css
        padding: 0 ! important;
                   ^^^^^^^^^^^ Style/Important: padding: !important outside base.css
      }
    CSS
  end

  def test_legacy_files_use_the_shorter_message
    expect_offense(Cop, <<~CSS, kind: :legacy)
      a { b: c !important }
               ^^^^^^^^^^ Style/Important: b: !important
    CSS
  end

  def test_base_css_may_use_important
    expect_no_offenses(Cop, "a { b: c !important }\n", kind: :base)
  end

  def test_no_offense_without_important_including_in_a_name_or_string
    expect_no_offenses(Cop, ".important { content: \"!important\"; --x: important; }\n")
  end

  def test_nested_rules_and_at_rules_are_visited
    expect_offense(Cop, <<~CSS)
      .a { @media (width >= 48rem) { &:hover { b: c !important } } }
                                                    ^^^^^^^^^^ Style/Important: b: !important outside base.css
    CSS
  end

  def test_multibyte_text_before_the_finding_does_not_shift_the_column
    expect_offense(Cop, <<~CSS)
      .a::before { content: "→→"; b: c !important }
                                       ^^^^^^^^^^ Style/Important: b: !important outside base.css
    CSS
  end

  def test_offers_no_autocorrect
    _, commissioner = run_cop(Cop, "a { b: c !important }\n", autocorrect: true)
    assert_nil commissioner.corrected_source
  end
end
