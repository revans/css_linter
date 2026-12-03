# frozen_string_literal: true

require_relative "../test_helper"
require "tmpdir"

class SelectorCopsTest < Minitest::Test
  include CopTesting
  Joined = CSSLinter::Cops::Nesting::AmpersandJoined
  Bem = CSSLinter::Cops::Naming::Bem
  Abbr = CSSLinter::Cops::Naming::Abbreviation
  State = CSSLinter::Cops::Naming::StateModifier
  Block = CSSLinter::Cops::Naming::BlockMatchesFile
  Root = CSSLinter::Cops::Structure::PageRoot

  def texts(cop, css, **opts)
    run_cop(cop, css, **opts).first.map { |o| [o.location.source, o.message.delete_prefix("#{o.cop_name}: ")] }
  end

  # ---- Nesting/AmpersandJoined
  def test_ampersand_joined_to_a_name
    out = texts(Joined, ".card { &__title { a: b } &--big { a: b } &-x { a: b } }\n")
    assert_equal ["&__title", "&--big", "&-x"], out.map(&:first)
    assert_match(/\A&__title: `&` joined to a name/, out[0][1])
  end

  def test_valid_ampersand_forms_are_fine
    expect_no_offenses(Joined, ".card { &:hover { a: b } &.x { a: b } &[a] { a: b } & .x { a: b } &::before { a: b } & > .y { a: b } }\n")
  end

  def test_joined_ampersand_inside_is_and_not_is_found
    assert_equal 1, texts(Joined, ".card { :is(&__a, .b) { a: b } }\n").size
  end

  def test_one_finding_per_rule
    assert_equal 1, texts(Joined, ".card { &__a, &__b { a: b } }\n").size
  end

  # ---- Naming/Bem
  def test_bem_valid_and_invalid_classes
    expect_no_offenses(Bem, ".card, .card__title, .card--big, .site-nav__item-link--is-big { a: b }\n")
    out = texts(Bem, ".Card, .card_x, .card__a__b, .card--a--b, .-x { a: b }\n")
    assert_equal [".Card", ".card_x", ".card__a__b", ".card--a--b"], out.map(&:first).first(4)
  end

  def test_bem_looks_inside_functional_pseudos_and_nested_rules
    out = texts(Bem, ".ok:not(.Bad) { & .Worse { a: b } }\n")
    assert_equal [".Bad", "& .Worse", ".Worse"], out.map(&:first)
  end

  def test_nested_rules_repeat_the_parents_classes
    # The old tool resolves selectors, so a bad parent class is reported again for every nested rule.
    out = texts(Bem, ".Bad { & .x { a: b } }\n")
    assert_equal 2, out.size
  end

  def test_bem_ignores_base_legacy_keyframes_and_font_face
    expect_no_offenses(Bem, ".Bad { a: b }\n", kind: :base)
    expect_no_offenses(Bem, ".Bad { a: b }\n", kind: :legacy)
    expect_no_offenses(Bem, "@keyframes s { from { a: b } to { a: b } }\n@font-face { font-family: X }\n")
  end

  def test_bem_ignores_class_text_in_attribute_values_and_strings
    expect_no_offenses(Bem, "a[href=\".Pdf\"] { a: b }\n")
  end

  # ---- Naming/Abbreviation
  def test_abbreviations
    out = texts(Abbr, ".btn, .card__msg, .user-bg--big, .x-card, .button { a: b }\n")
    assert_equal [".btn", ".card__msg", ".user-bg--big", ".x-card"], out.map(&:first)
    assert_match(/no abbreviated words \(btn\)/, out[0][1])
    assert_match(/\(x \(a one-letter prefix\)\)/, out[3][1])
  end

  def test_abbreviation_words_can_be_extended_by_config
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".css_linter.yml"), "Naming/Abbreviation:\n  AdditionalWords: [sidebr]\n")
      out = run_cop(Abbr, ".sidebr { a: b }\n", config: CSSLinter::Config.load(File.join(dir, ".css_linter.yml"))).first
      assert_equal 1, out.size
    end
  end

  # ---- Naming/StateModifier
  def test_state_modifiers
    out = texts(State, ".tab--active, .tab--big, .tab__panel--hidden, .tab--is-open { a: b }\n")
    assert_equal [".tab--active", ".tab__panel--hidden"], out.map(&:first)
  end

  # ---- Naming/BlockMatchesFile
  def test_component_file_styles_its_own_block
    out = texts(Block, ".card, .card__t, .tab { a: b }\n", kind: :component, path: "components/card.css")
    assert_equal [".tab"], out.map(&:first)
    assert_match(/this file styles the block `card`, and `tab` is another block/, out[0][1])
  end

  def test_forms_file_classes_start_with_form
    out = texts(Block, ".form, .form-field, .formal, .field { a: b }\n", kind: :forms, path: "core/forms.css")
    assert_equal [".formal", ".field"], out.map(&:first)
  end

  def test_block_matches_file_only_runs_on_components_and_forms
    expect_no_offenses(Block, ".tab { a: b }\n", kind: :page, path: "pages/card.css")
  end

  # ---- Structure/PageRoot
  def test_page_rules_sit_under_data_page
    css = "[data-page=\"home\"] .hero { a: b }\nbody[data-page='home'] { a: b }\n:root[data-page=\"home\"] .x { a: b }\n.hero { a: b }\n"
    out = texts(Root, css, kind: :page, path: "pages/home.css")
    assert_equal [".hero"], out.map(&:first)
    assert_match(/\A\.hero: every rule in a page file sits under \[data-page="home"\]/, out[0][1])
  end

  def test_page_root_ignores_nested_rules_and_other_kinds
    expect_no_offenses(Root, "[data-page=\"home\"] { .hero { a: b } & .x { a: b } }\n", kind: :page, path: "pages/home.css")
    expect_no_offenses(Root, ".hero { a: b }\n", kind: :component, path: "components/home.css")
  end

  def test_page_root_names_the_file
    assert_equal 1, texts(Root, "[data-page=\"about\"] .a { a: b }\n", kind: :page, path: "pages/home.css").size
  end

  def test_page_root_checks_rules_inside_media
    assert_equal 1, texts(Root, "@media (width >= 48rem) { .hero { a: b } }\n", kind: :page, path: "pages/home.css").size
  end
end
