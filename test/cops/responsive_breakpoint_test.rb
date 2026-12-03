# frozen_string_literal: true

require_relative "../test_helper"

class ResponsiveBreakpointTest < Minitest::Test
  include CopTesting
  Cop = CSSLinter::Cops::Responsive::Breakpoint
  MSG = "the only breakpoints are (width >= 48rem) and (width >= 64rem), mobile-first"

  def test_the_two_allowed_breakpoints_in_both_spellings
    expect_no_offenses(Cop, "@media (width >= 48rem) { a { b: c } }\n@media (width >= 64rem) { a { b: c } }\n" \
                            "@media (min-width: 48rem) { a { b: c } }\n@media (min-width:64rem) { a { b: c } }\n@media (width>=48rem) { a { b: c } }\n")
  end

  def test_other_widths_are_reported_one_finding_per_condition
    expect_findings(Cop, "@media (min-width: 761px) and (max-width: 1100px) { a { b: c } }\n",
                    [["(min-width: 761px)", "(min-width: 761px): #{MSG}"], ["(max-width: 1100px)", "(max-width: 1100px): #{MSG}"]])
  end

  def test_other_rem_values_and_heights_and_wrong_direction
    expect_findings(Cop, "@media (width >= 50rem) {}\n@media (height >= 40rem) {}\n@media (width <= 48rem) {}\n@media (max-width: 48rem) {}\n",
                    [["(width >= 50rem)", "(width >= 50rem): #{MSG}"], ["(height >= 40rem)", "(height >= 40rem): #{MSG}"],
                     ["(width <= 48rem)", "(width <= 48rem): #{MSG}"], ["(max-width: 48rem)", "(max-width: 48rem): #{MSG}"]])
  end

  def test_conditions_that_are_not_about_size_are_ignored
    expect_no_offenses(Cop, "@media (prefers-reduced-motion: reduce) { a { b: c } }\n@media print { a { b: c } }\n@media (hover: hover) and (pointer: fine) {}\n")
  end

  def test_grouped_conditions_are_searched
    expect_findings(Cop, "@media ((width >= 48rem) and (height >= 30rem)) {}\n", [["(height >= 30rem)", "(height >= 30rem): #{MSG}"]])
  end

  def test_media_nested_in_a_rule
    expect_findings(Cop, ".a { @media (min-width: 700px) { b: c } }\n", [["(min-width: 700px)", "(min-width: 700px): #{MSG}"]])
  end

  def test_container_and_supports_are_not_checked_as_in_the_old_tool
    expect_no_offenses(Cop, "@container (width >= 30rem) {}\n@supports (width: 10px) {}\n")
  end

  def test_legacy_files_are_not_checked
    expect_no_offenses(Cop, "@media (max-width: 700px) {}\n", kind: :legacy)
  end
end
