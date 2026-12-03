# frozen_string_literal: true

require_relative "../test_helper"

class CrossFileCopsTest < Minitest::Test
  include CopTesting
  Undefined = CSSLinter::Cops::Tokens::Undefined
  Declaration = CSSLinter::Cops::Tokens::Declaration
  NoRestyle = CSSLinter::Cops::Structure::NoRestyle
  Index = CSSLinter::Cops::Structure::ComponentIndex
  LegacyFile = CSSLinter::Cops::Structure::LegacyFile

  # A project of { rel => [kind, css] } plus the components.md text.
  def project(files = {}, **kw)
    index = kw.delete(:index) || ""
    unloaded = kw.delete(:unloaded) || []
    files = files.merge(kw) # braceless `"a.css" => ...` arguments arrive as keywords
    sources = files.to_h { |rel, (kind, css)| [rel, CSSLinter::ProcessedSource.new(css, path: rel, rel: rel, kind: kind)] }
    CSSLinter::Project.new(sources, index_text: index, unloaded: unloaded)
  end

  def msgs(cop, css, **opts) = run_cop(cop, css, **opts).first.map { |o| o.message.delete_prefix("#{o.cop_name}: ") }

  # ---- Project
  def test_project_facts
    pr = project("components/card.css" => [:component, ".card { --card-a: 1 }"], "pages/home.css" => [:page, ".x { --home-a: 1 }"],
                 "walk/x.css" => [:legacy, "@font-face { --font-z: 1 }"], "components/tab.css" => [:component, ""],
                 "core/forms.css" => [:forms, ".form { --form-a: 1 }"])
    assert_equal %w[card tab].to_set, pr.component_blocks
    assert_equal %w[--card-a --home-a --font-z --form-a].sort, pr.declared_anywhere.keys.sort
    assert_equal %w[--card-a --form-a], pr.component_declared.keys.sort
  end

  def test_index_lines_in_every_spelling
    pr = project({}, index: "- card: a. Used in: x.\n* `tab`: b.\n  nav-bar : c.\nnot a line\n## head: no\n")
    assert_equal %w[card tab nav-bar].to_set, pr.index_blocks
  end

  # ---- Tokens/Undefined
  def test_an_undeclared_var_is_reported_unless_it_has_a_fallback
    pr = project("core/tokens.css" => [:tokens, ":root { --color-a: 1 }"])
    css = ".a { b: var(--color-a); c: var(--nope); d: var( --nope2 ); e: var(--nope3, 1px); f: calc(var(--nope4) + var(--color-a)); g: var(--x, var(--nope5)) }\n"
    assert_equal ["--nope is used here and declared nowhere", "--nope2 is used here and declared nowhere", "--nope4 is used here and declared nowhere",
                  "--nope5 is used here and declared nowhere"], msgs(Undefined, css, project: pr)
  end

  def test_undefined_looks_at_files_of_every_kind_but_skips_legacy_and_font_face
    pr = project("walk/x.css" => [:legacy, ":root { --old: 1 }"])
    expect_no_offenses(Undefined, ".a { b: var(--old) }\n", project: pr)
    expect_no_offenses(Undefined, "@font-face { src: var(--nope) }\n")
    expect_no_offenses(Undefined, ".a { b: var(--nope) }\n", kind: :legacy)
  end

  # ---- Tokens/Declaration
  def test_component_tokens_start_with_the_file_name
    out = msgs(Declaration, ".card { --card-a: var(--x); --tab-a: var(--x); }\n", path: "components/card.css")
    assert_equal ["--tab-a: a component token starts with --card-"], out
  end

  def test_forms_tokens_start_with_form
    out = msgs(Declaration, ".form { --form-a: 1; --x: 1 }\n", kind: :forms, path: "core/forms.css")
    assert_equal ["--x: a forms.css token starts with --form-"], out
  end

  def test_page_may_only_set_a_component_token_to_another_token
    pr = project("components/card.css" => [:component, ".card { --card-pad: 1 }"])
    css = "[data-page=\"h\"] { --card-pad: var(--space-2); --card-pad: calc(var(--a) * 2); --card-pad: 8px; --card-pad: var(--a, 8px); --mine: var(--a); }\n"
    out = msgs(Declaration, css, kind: :page, path: "pages/h.css", project: pr)
    assert_equal ["--card-pad: a page sets a component token only to another token, not 8px",
                  "--card-pad: a page sets a component token only to another token, not var(--a, 8px)",
                  "--mine: a page may only set a token a component declares"], out
  end

  def test_layout_value_text_is_cut_at_thirty_characters
    pr = project("components/card.css" => [:component, ".card { --card-pad: 1 }"])
    out = msgs(Declaration, ".w { --card-pad: 1234567890123456789012345678901234567890 }\n", kind: :layout, path: "core/layouts/w.css", project: pr)
    assert_equal ["--card-pad: a layout sets a component token only to another token, not 123456789012345678901234567890"], out
  end

  def test_base_declares_no_custom_properties_and_other_kinds_are_not_checked
    assert_equal ["--a: base.css declares no custom properties"], msgs(Declaration, "html { --a: 1 }\n", kind: :base, path: "core/base.css")
    expect_no_offenses(Declaration, ":root { --anything: 1 }\n", kind: :tokens, path: "core/tokens.css")
    expect_no_offenses(Declaration, "@property --x { syntax: '*' }\n@font-face { --y: 1 }\n", kind: :base, path: "core/base.css")
  end

  # ---- Structure/NoRestyle
  def test_a_page_that_styles_a_component_block_is_reported
    pr = project("components/card.css" => [:component, ""])
    out = msgs(NoRestyle, "[data-page=\"h\"] .card { color: var(--c); }\n[data-page=\"h\"] .card__t { --card-a: 1; }\n[data-page=\"h\"] .hero { margin: 0 }\n",
               kind: :page, path: "pages/h.css", project: pr)
    assert_equal [".card: a page sets a component's tokens and never restyles it; give the component a token, a modifier or a state"], out
  end

  def test_no_restyle_only_runs_on_pages_and_layouts
    pr = project("components/card.css" => [:component, ""])
    expect_no_offenses(NoRestyle, ".card { color: red }\n", kind: :component, path: "components/tab.css", project: pr)
  end

  # ---- Structure/ComponentIndex
  def test_a_component_needs_a_line_in_the_index
    assert_equal ["components.md has no line `card: purpose. Used in: pages. Not for: case.`"], msgs(Index, "", path: "components/card.css")
    expect_no_offenses(Index, "", path: "components/card.css", project: project({}, index: "card: a. Used in: x. Not for: y.\n"))
    expect_no_offenses(Index, "", path: "core/forms.css", kind: :forms)
  end

  # ---- Structure/LegacyFile
  def test_legacy_files_say_why
    assert_equal ["outside the structure: it sits in the legacy layer until its styles move in"], msgs(LegacyFile, "", kind: :legacy, path: "walkthrough/x.css")
    assert_equal ["core is a closed list: it sits in the legacy layer until its styles move in"], msgs(LegacyFile, "", kind: :legacy, path: "core/extra.css")
    assert_equal ["listed as unloaded: it sits in the legacy layer until its styles move in"],
                 msgs(LegacyFile, "", kind: :legacy, path: "previews/y.css", project: project({}, unloaded: ["previews/*.css"]))
  end

  def test_legacy_file_does_not_run_on_structured_files
    expect_no_offenses(LegacyFile, "", kind: :component)
  end
end
