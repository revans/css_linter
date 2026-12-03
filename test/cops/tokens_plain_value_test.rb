# frozen_string_literal: true

require_relative "../test_helper"

class TokensPlainValueTest < Minitest::Test
  include CopTesting
  Cop = CSSLinter::Cops::Tokens::PlainValue

  def test_hex_colours_of_every_length
    expect_findings(Cop, ".a { color: #fff; background: #19262b; border-color: #11223344; }\n",
                    [["#fff", "color: #fff"], ["#19262b", "background: #19262b"], ["#11223344", "border-color: #11223344"]])
  end

  def test_a_hash_that_is_not_a_hex_colour_is_left_alone
    expect_no_offenses(Cop, ".a { b: #12 #1234567890; }\n")
  end

  def test_colour_functions_are_reported_whole_and_their_numbers_too
    expect_findings(Cop, ".a { color: rgb(0 0 0 / 50%); }\n",
                    [["rgb(0 0 0 / 50%)", "color: rgb(0 0 0 / 50%)"], ["50%", "color: 50%"]])
  end

  def test_lengths_and_times_but_not_zero_or_unitless_or_other_units
    expect_findings(Cop, ".a { margin: 0 0px 1px -2px; transition: 200ms 1s; width: 1fr; rotate: 45deg; line-height: 0; }\n",
                    [["1px", "margin: 1px"], ["-2px", "margin: -2px"], ["200ms", "transition: 200ms"], ["1s", "transition: 1s"]])
  end

  def test_uppercase_units_count_too
    expect_findings(Cop, ".a { margin: 4PX; }\n", [["4PX", "margin: 4PX"]])
  end

  def test_each_distinct_literal_is_reported_once_per_declaration
    expect_findings(Cop, ".a { margin: 4px 4px 8px 4px; }\n", [["4px", "margin: 4px"], ["8px", "margin: 8px"]])
  end

  def test_fallbacks_calc_and_nested_functions_are_searched
    expect_findings(Cop, ".a { margin: var(--space, 4px) calc(var(--x) + 2rem); }\n", [["4px", "margin: 4px"], ["2rem", "margin: 2rem"]])
  end

  def test_strings_urls_and_custom_property_names_are_not_values
    expect_no_offenses(Cop, ".a { content: \"12px #fff\"; background: url(a-12px.png); margin: var(--space-4px); font-family: \"Font 12\"; }\n")
  end

  def test_percentages
    expect_findings(Cop, ".a { width: 100%; height: 0%; top: 50%; transform: translate(-50%, 10%); background-position: 50% 25%; }\n",
                    [["50%", "top: 50%"]])
  end

  def test_percentages_are_allowed_when_the_value_uses_color_mix
    expect_findings(Cop, ".a { color: color-mix(in srgb, var(--a) 40%, var(--b)); width: 40%; }\n", [["40%", "width: 40%"]])
  end

  def test_bare_numbers_for_the_flagged_properties
    expect_findings(Cop, ".a { z-index: 10; font-weight: 600; line-height: 1.5; opacity: 0.5; flex: 1; }\n",
                    [["10", "z-index: 10"], ["600", "font-weight: 600"], ["1.5", "line-height: 1.5"], ["0.5", "opacity: 0.5"]])
    expect_no_offenses(Cop, ".a { z-index: 0; opacity: 1; opacity: 0; line-height: var(--x); }\n")
  end

  def test_named_colours_only_in_colour_properties_and_not_inside_functions
    expect_findings(Cop, ".a { border: 1px solid red; color: var(--c, red); outline-color: Blue; content: red; animation-name: red; }\n",
                    [["1px", "border: 1px"], ["red", "border: red"], ["Blue", "outline-color: blue"]])
  end

  def test_transparent_inherit_and_currentcolor_are_fine
    expect_no_offenses(Cop, ".a { color: currentcolor; background: transparent; border-color: inherit; }\n")
  end

  def test_nothing_is_checked_inside_font_face_property_page_or_counter_style
    expect_no_offenses(Cop, "@font-face { font-family: X; font-weight: 400; unicode-range: U+0025-00FF; size-adjust: 90%; }\n" \
                            "@property --x { syntax: \"<length>\"; initial-value: 0px; inherits: false }\n@page { margin: 2cm }\n")
  end

  def test_keyframe_declarations_are_checked
    expect_findings(Cop, "@keyframes s { from { transform: translateY(8px); } }\n", [["8px", "transform: 8px"]])
  end

  # ---- where it runs
  def test_a_component_custom_property_is_checked_outside_the_tokens_section_only
    css = "/* @tokens */\n.a { --a-gap: 8px; }\n/* @component */\n.a { --a-pad: 4px; }\n"
    out, = run_cop(Cop, css, kind: :component)
    assert_equal [4], out.map(&:line)
  end

  def test_custom_properties_in_tokens_page_layout_and_base_files_are_not_this_cops_business
    %i[tokens page layout base].each { |kind| expect_no_offenses(Cop, ":root { --x: 8px; --c: #fff; }\n", kind: kind) }
  end

  def test_forms_custom_properties_are_checked
    out, = run_cop(Cop, ".form { --form-gap: 8px; }\n", kind: :forms)
    assert_equal 1, out.size
  end

  def test_color_scheme_in_tokens_is_skipped_but_other_plain_values_there_are_not
    expect_no_offenses(Cop, ":root { color-scheme: light dark; }\n", kind: :tokens)
    out, = run_cop(Cop, "a { margin: 8px; }\n", kind: :tokens)
    assert_equal 1, out.size
  end

  def test_legacy_files_are_checked_including_custom_properties
    out, = run_cop(Cop, ":root { --x: 8px; }\na { margin: 4px }\n", kind: :legacy)
    assert_equal [1, 2], out.map(&:line)
  end

  # ---- multi-line values and directives
  def test_a_multi_line_value_reports_the_line_of_the_literal
    out, = run_cop(Cop, ".a {\n  background: linear-gradient(\n    110deg,\n    var(--x) 60%\n  );\n}\n")
    assert_equal [4], out.map(&:line)
  end

  def test_disable_next_line_above_the_declaration_covers_a_literal_further_down
    css = ".a {\n  /* css_linter:disable-next-line Tokens/PlainValue -- design-fixed stop */\n  background: linear-gradient(\n    110deg,\n    var(--x) 60%\n  );\n  margin: 4px;\n}\n"
    out, = run_cop(Cop, css)
    assert_equal [7], out.map(&:line)
  end

  def test_multibyte_text_before_a_literal_does_not_shift_it
    expect_findings(Cop, ".a::before { content: \"→→\"; margin: 4px; }\n", [["4px", "margin: 4px"]])
  end
end
