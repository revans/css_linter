# frozen_string_literal: true

require_relative "../test_helper"

class AnatomyCopsTest < Minitest::Test
  include CopTesting
  Name = CSSLinter::Cops::Structure::StylesheetName
  Header = CSSLinter::Cops::Structure::HeaderComment
  Sections = CSSLinter::Cops::Structure::Sections
  Outside = CSSLinter::Cops::Structure::RuleOutsideSection
  Content = CSSLinter::Cops::Structure::SectionContent
  TokSection = CSSLinter::Cops::Tokens::Section

  def msgs(cop, css, **opts) = run_cop(cop, css, **opts).first.map { |o| o.message.delete_prefix("#{o.cop_name}: ") }
  def lines(cop, css, **opts) = run_cop(cop, css, **opts).first.map(&:line)

  # ---- StylesheetName
  def test_file_names
    expect_no_offenses(Name, "", path: "components/data-table.css")
    assert_equal ["Card.css is not lowercase kebab-case"], msgs(Name, "", path: "components/Card.css")
    assert_equal 1, msgs(Name, "", path: "components/data_table.css").size
    assert_equal 1, msgs(Name, "", path: "components/-x.css").size
  end

  def test_page_files_may_use_underscores
    expect_no_offenses(Name, "", path: "pages/my_page.css", kind: :page)
  end

  # ---- HeaderComment
  def test_header_comment_right_wrong_and_missing
    path = "components/card.css"
    expect_no_offenses(Header, "/* card (component): a card. */\n.a { b: c }\n", path: path)
    expect_no_offenses(Header, "\n\n  /*\n card (component): purpose\n*/\n", path: path)
    assert_equal ["the first comment should read `card (component): purpose.`"], msgs(Header, "/* the card */\n", path: path)
    assert_equal ["the file should open with a header comment: `card (component): purpose.`"], msgs(Header, ".a { b: c }\n", path: path)
    assert_equal 1, msgs(Header, "/* card (component): */\n", path: path).size, "a header needs a purpose"
  end

  def test_header_word_by_kind
    expect_no_offenses(Header, "/* forms (core): x */\n", path: "core/forms.css", kind: :forms)
    expect_no_offenses(Header, "/* wide (layout): x */\n", path: "core/layouts/wide.css", kind: :layout)
    assert_equal 1, msgs(Header, "/* home (component): x */\n", path: "pages/home.css", kind: :page).size
  end

  # ---- Sections
  FULL = "/* @tokens */\n/* @component */\n/* @variants */\n/* @states */\n/* @responsive */\n"

  def test_a_complete_component_file_is_fine
    expect_no_offenses(Sections, FULL)
  end

  def test_missing_unknown_duplicate_and_out_of_order
    out = msgs(Sections, "/* @component */\n/* @tokens */\n/* @oops */\n/* @component */\n")
    assert_includes out, "missing section marker /* @variants */"
    assert_includes out, "missing section marker /* @states */"
    assert_includes out, "unknown section @oops (this kind of file has: @tokens, @component, @variants, @states, @responsive)"
    assert_includes out, "section @component appears more than once"
    assert_includes out, "sections are out of order: expected @tokens, @component"
  end

  def test_a_marker_inside_a_rule_is_reported_except_in_tokens
    assert_includes msgs(Sections, FULL + ".a { /* @tokens */ b: c }\n"), "section marker @tokens should sit at the top level of the file, not inside a rule"
  end

  def test_tokens_file_needs_a_contents_comment_listing_every_section
    sections = CSSLinter::FileAnatomy::SECTIONS[:tokens]
    body = sections.map { |s| "/* @#{s} */\n" }.join
    toc = "/* tokens (core): x. #{sections.map { |s| "@#{s}" }.join(' ')} */\n"
    expect_no_offenses(Sections, toc + body, kind: :tokens, path: "core/tokens.css")
    out = msgs(Sections, "/* tokens (core): x. @color @font */\n" + body, kind: :tokens, path: "core/tokens.css")
    assert_equal 1, out.size
    assert_match(/\Athe contents comment before the first section should list @line, @space/, out[0])
  end

  def test_sections_are_reported_on_the_marker_line_or_line_one
    assert_equal [3], lines(Sections, "\n\n/* @oops */\n" + FULL)
    assert_equal [1], lines(Sections, FULL.sub("/* @states */\n", ""))
  end

  # ---- RuleOutsideSection
  def test_rule_before_marker_counts_each_top_level_item
    assert_equal [1, 2, 3], lines(Outside, ".a { b: c }\n@media (a) { .x { b: c } }\n@import \"x\";\n/* @tokens */\n.b { c: d }\n")
  end

  def test_comments_and_nested_rules_do_not_count
    expect_no_offenses(Outside, "/* header */\n/* @tokens */\n.a { .b { c: d } }\n")
  end

  def test_rule_outside_section_skips_tokens_and_legacy
    expect_no_offenses(Outside, ".a { b: c }\n", kind: :tokens)
    expect_no_offenses(Outside, ".a { b: c }\n", kind: :legacy)
  end

  # ---- SectionContent
  def test_tokens_section_holds_custom_properties_only
    css = "/* @tokens */\n:root { --a-x: var(--y); }\n.a { color: var(--c); }\n.b { --a-y: var(--y); color: red }\n"
    assert_equal [3, 4], lines(Content, css)
    assert_equal ["@tokens holds custom property declarations only"] * 2, msgs(Content, css)
  end

  def test_responsive_holds_media_container_and_supports_only
    css = "/* @responsive */\n@media (width >= 48rem) { .a { b: c } }\n@container (width >= 30rem) { .a { b: c } }\n@supports (a: b) { .a { b: c } }\n.b { c: d }\n@layer x;\n@keyframes k { from { a: b } }\n"
    assert_equal [5, 6, 7], lines(Content, css)
  end

  def test_other_sections_are_not_checked_for_content
    expect_no_offenses(Content, "/* @component */\n.a { b: c }\n")
  end

  # ---- Tokens/Section
  def test_tokens_belong_under_their_category_section
    css = "/* @color */\n:root { --color-bg: 1; --space-1: 2; }\n/* @space */\n:root { --space-2: 3; --weird: 4; --breakpoint-md: 5; }\n"
    out = msgs(TokSection, css, kind: :tokens, path: "core/tokens.css")
    assert_equal ["--space-1 belongs under @space, not @color",
                  "--weird: the first word of a shared token is one of color, font, line, space, size, stack, radius, border, shadow, opacity, motion, breakpoint",
                  "--breakpoint-md belongs under @breakpoints, not @space"], out
  end

  def test_token_before_any_section_says_nothing
    assert_equal ["--space-1 belongs under @space, not @nothing"], msgs(TokSection, ":root { --space-1: 2; }\n", kind: :tokens, path: "core/tokens.css")
  end

  def test_token_section_only_runs_on_tokens_and_ignores_font_face
    expect_no_offenses(TokSection, ":root { --weird: 1 }\n", kind: :component)
    expect_no_offenses(TokSection, "@font-face { --weird: 1 }\n", kind: :tokens, path: "core/tokens.css")
  end
end
