# frozen_string_literal: true

require_relative "../test_helper"
require "tmpdir"
require "stringio"
require "fileutils"

class FrameworkTest < Minitest::Test
  include CopTesting

  # A cop that raises, and one that corrects, defined here so the shipped cops stay as they are.
  class Boom < CSSLinter::Cop
    def on_decl(_node) = raise("boom")
  end
  Registry = CSSLinter::Registry

  class TrailingZero < CSSLinter::Cop
    def on_decl(node)
      return unless node.loc.expression.source.end_with?(".0")
      add_offense(node, message: "drop .0") { |c| c.remove(::Parser::Source::Range.new(node.loc.expression.source_buffer, node.loc.expression.end_pos - 2, node.loc.expression.end_pos)) }
    end
  end

  # These tests are about the framework, so by default only the two cops they were written around are on; the other
  # cops have their own tests, and each one added would otherwise find something in these tiny fixture files.
  FRAMEWORK_COPS = %w[Style/Important Lint/Syntax].freeze

  def only_framework_cops
    (Registry.names - FRAMEWORK_COPS).reject { |n| n.start_with?("TmpCop/", "FrameworkTest/") }.map { |n| "#{n}:\n  Enabled: false\n" }.join
  end

  def with_project(files, config: "root: .\n")
    Dir.mktmpdir("css_linter_test") do |dir|
      File.write(File.join(dir, ".css_linter.yml"), config.include?("Enabled") ? config : config + only_framework_cops)
      files.each do |rel, text|
        FileUtils.mkdir_p(File.dirname(File.join(dir, rel)))
        File.write(File.join(dir, rel), text)
      end
      Dir.chdir(dir) { yield dir }
    end
  end

  def cli(*args)
    out = StringIO.new
    err = StringIO.new
    code = CSSLinter::CLI.new(args.dup, out: out, err: err).run
    [code, out.string, err.string]
  end

  # ---- registry and names
  def test_registry_names_come_from_the_class_name
    assert_equal "Style/Important", CSSLinter::Cops::Style::Important.cop_name
    assert_includes Registry.names, "Lint/Syntax"
    assert Registry.known?("Style/Important")
    refute Registry.known?("Nope/Nope")
  end

  # ---- file kinds
  def test_file_kinds_follow_the_old_tools_table
    k = CSSLinter::FileKind
    assert_equal :tokens, k.for("core/tokens.css")
    assert_equal :base, k.for("core/base.css")
    assert_equal :forms, k.for("core/forms.css")
    assert_equal :layout, k.for("core/layouts/app.css")
    assert_equal :component, k.for("components/card.css")
    assert_equal :page, k.for("pages/home.css")
    assert_equal :legacy, k.for("walkthrough/x.css")
    assert_equal :legacy, k.for("components/nested/x.css")
    assert_equal :legacy, k.for("core/other.css")
    assert_equal :legacy, k.for("components/content.css", ["components/content.css"])
    assert_equal :legacy, k.for("components/x.css", ["components/*.css"])
  end

  # ---- commissioner
  def test_a_cop_that_raises_does_not_stop_the_others
    config = CSSLinter::Config.load(nil)
    ps = CSSLinter::ProcessedSource.new("a { b: c !important }\n", path: "components/x.css", rel: "components/x.css", kind: :component)
    c = CSSLinter::Commissioner.new(config, cop_classes: [Boom, CSSLinter::Cops::Style::Important])
    offenses = c.investigate(ps)
    assert_equal ["Style/Important"], offenses.map(&:cop_name)
    assert_equal ["FrameworkTest/Boom"], c.errors.map(&:cop_name).uniq
  end

  def test_offenses_come_back_sorted_by_position
    offenses, = run_cop(CSSLinter::Cops::Style::Important, "a { b: c !important }\nd { e: f !important }\n")
    assert_equal [1, 2], offenses.map(&:line)
  end

  def test_deeply_nested_input_does_not_overflow_the_walk
    css = ".a{" * 250 + "b: c !important" + "}" * 250
    offenses, = run_cop(CSSLinter::Cops::Style::Important, css)
    assert_equal 1, offenses.size
  end

  def test_autocorrect_applies_a_correction_and_keeps_everything_else
    expect_correction(TrailingZero, "a { b: 1.0 }\nc { d: 2.0 }\n", "a { b: 1 }\nc { d: 2 }\n")
  end

  def test_a_correction_for_a_disabled_line_is_not_applied
    src = "/* css_linter:disable-next-line FrameworkTest/TrailingZero -- x */\na { b: 1.0 }\nc { d: 2.0 }\n"
    offenses, commissioner = run_cop(TrailingZero, src, autocorrect: true)
    assert_equal [3], offenses.map(&:line)
    assert_equal "/* css_linter:disable-next-line FrameworkTest/TrailingZero -- x */\na { b: 1.0 }\nc { d: 2 }\n", commissioner.corrected_source
  end

  # ---- directives
  def test_disable_enable_with_reason
    css = <<~CSS
      a { b: c !important }
      /* css_linter:disable Style/Important -- vendor widget */
      d { e: f !important }
      /* css_linter:enable Style/Important */
      g { h: i !important }
    CSS
    offenses, = run_cop(CSSLinter::Cops::Style::Important, css)
    assert_equal [1, 5], offenses.map(&:line)
  end

  def test_disable_next_line_covers_one_line_only
    css = "/* css_linter:disable-next-line Style/Important -- why */\na { b: c !important }\nd { e: f !important }\n"
    offenses, = run_cop(CSSLinter::Cops::Style::Important, css)
    assert_equal [3], offenses.map(&:line)
  end

  def test_all_switches_every_cop
    css = "/* css_linter:disable all -- generated file */\na { b: c !important }\n"
    offenses, = run_cop(CSSLinter::Cops::Style::Important, css)
    assert_empty offenses
  end

  def test_a_disable_without_a_reason_does_nothing_and_is_reported
    css = "/* css_linter:disable Style/Important */\na { b: c !important }\n"
    offenses, = run_cop(CSSLinter::Cops::Style::Important, css)
    assert_equal ["Lint/DirectiveReason", "Style/Important"], offenses.map(&:cop_name).sort
  end

  def test_the_reason_report_cannot_be_disabled
    css = "/* css_linter:disable all -- ok */\n/* css_linter:disable Style/Important */\na { b: c }\n"
    offenses, = run_cop(CSSLinter::Cops::Style::Important, css)
    assert_equal ["Lint/DirectiveReason"], offenses.map(&:cop_name)
  end

  def test_an_enable_needs_no_reason
    css = "/* css_linter:disable Style/Important -- why */\n/* css_linter:enable Style/Important */\na { b: c !important }\n"
    offenses, = run_cop(CSSLinter::Cops::Style::Important, css)
    assert_equal [3], offenses.map(&:line)
  end

  # ---- config
  def test_default_config_enables_the_shipped_cops_and_has_no_ruby_cops
    c = CSSLinter::Config.load(nil)
    assert c.enabled?("Style/Important")
    refute c.send(:instance_variable_get, :@hash).key?("Layout/LineLength")
  end

  def test_project_config_turns_a_cop_off_and_sets_root_legacy
    with_project({ "core/tokens.css" => "a{}" }, config: "root: sub\nlegacy: [components/x.css]\nStyle/Important:\n  Enabled: false\n") do |dir|
      c = CSSLinter::Config.load(File.join(dir, ".css_linter.yml"))
      refute c.enabled?("Style/Important")
      assert_equal File.join(File.realpath(dir), "sub"), File.realpath(File.dirname(c.root)).then { |p| File.join(p, File.basename(c.root)) }
      assert_equal ["components/x.css"], c.legacy
    end
  end

  def test_an_unknown_cop_name_is_an_error_naming_the_known_ones
    with_project({}, config: "Style/Nope:\n  Enabled: true\n") do |dir|
      e = assert_raises(CSSLinter::ConfigError) { CSSLinter::Config.load(File.join(dir, ".css_linter.yml")) }
      assert_match(/unknown cop `Style\/Nope`.*Style\/Important/, e.message)
    end
  end

  def test_an_unknown_setting_is_an_error
    with_project({}, config: "rooot: x\n") do |dir|
      assert_raises(CSSLinter::ConfigError) { CSSLinter::Config.load(File.join(dir, ".css_linter.yml")) }
    end
  end

  def test_inherit_from_and_per_cop_exclude_resolve_against_the_config_folder_from_any_cwd
    with_project({ "base.yml" => "Style/Important:\n  Enabled: true\n", "pages/x.css" => "a { b: c !important }\n", "components/y.css" => "a { b: c !important }\n" },
                 config: "inherit_from: base.yml\nStyle/Important:\n  Exclude: ['pages/**/*']\n") do |dir|
      c = CSSLinter::Config.load(File.join(dir, ".css_linter.yml"))
      Dir.chdir("/") do
        refute c.cop_includes_file?("Style/Important", File.join(dir, "pages/x.css"))
        assert c.cop_includes_file?("Style/Important", File.join(dir, "components/y.css"))
      end
    end
  end

  def test_all_cops_exclude
    with_project({}, config: "AllCops:\n  Exclude: ['legacy/**/*']\n") do |dir|
      c = CSSLinter::Config.load(File.join(dir, ".css_linter.yml"))
      assert c.file_excluded?(File.join(dir, "legacy/a.css"))
      refute c.file_excluded?(File.join(dir, "components/a.css"))
    end
  end

  def test_a_missing_config_file_is_a_config_error
    assert_raises(CSSLinter::ConfigError) { CSSLinter::Config.load("/nonexistent/.css_linter.yml") }
  end

  # ---- CLI, end to end
  def test_cli_reports_findings_and_ends_with_one_json_line
    with_project({ "components/card.css" => "a { b: c !important }\n", "core/base.css" => "a { b: c !important }\n" }) do
      code, out, = cli
      assert_equal 1, code
      last = JSON.parse(out.lines.last)
      assert_equal "failed", last["status"]
      assert_equal 1, last["over"]
      assert_match(/components\/card.css:1  b: !important outside base.css/, out)
      refute_match(/core\/base.css:/, out)
      assert_match(/\(base 1, component 1\)/, out)
    end
  end

  def test_cli_ok_run_exits_zero_with_status_ok
    with_project({ "components/card.css" => ".card { color: var(--card-color); }\n" }) do
      code, out, = cli
      assert_equal 0, code
      assert_equal "ok", JSON.parse(out.lines.last)["status"]
    end
  end

  def test_cli_explicit_path_and_only
    with_project({ "components/a.css" => "a { b: c !important }\n", "components/b.css" => "}\n" }) do
      code, out, = cli("--only", "Style/Important", "components/a.css")
      assert_equal 1, code
      assert_match(/a.css:1/, out)
      refute_match(/b.css/, out.lines[1..].join.sub(/\(.*\)/, ""))
    end
  end

  def test_cli_formats
    with_project({ "components/a.css" => "a { b: c !important }\n" }) do
      %w[simple clang emacs json github].each do |f|
        code, out, = cli("-f", f)
        assert_equal 1, code, f
        assert_match(/Style\/Important/, out, f)
      end
      _, out, = cli("-f", "json")
      assert_equal 1, JSON.parse(out)["summary"]["offense_count"]
    end
  end

  def test_cli_bad_config_and_bad_format_exit_two_with_a_message
    with_project({}, config: "Style/Nope:\n  Enabled: true\n") do
      code, _, err = cli
      assert_equal 2, code
      assert_match(/unknown cop/, err)
    end
    with_project({ "components/a.css" => "a{}" }) do
      code, _, err = cli("-f", "nope")
      assert_equal 2, code
      assert_match(/unknown format/, err)
    end
  end

  def test_cli_list_cops
    with_project({}, config: "Style/Important:\n  Enabled: false\n") do
      _, out, = cli("--list-cops")
      assert_includes out, "Style/Important (disabled)"
      assert_includes out, "Lint/Syntax\n"
    end
  end

  def test_cli_autocorrect_rewrites_the_file_and_a_second_run_is_clean
    klass = Class.new(CSSLinter::Cop) { def on_decl(n) = (n.source.end_with?(".0") && add_offense(n, message: "drop .0") { |c| c.remove(::Parser::Source::Range.new(n.loc.expression.source_buffer, n.loc.expression.end_pos - 2, n.loc.expression.end_pos)) }) }
    CSSLinter::Cops.const_set(:TmpCop, Module.new)
    CSSLinter::Cops::TmpCop.const_set(:Zero, klass)
    CSSLinter::Registry.register(klass)
    with_project({ "components/a.css" => "a { b: 1.0 }\n" }) do
      code, = cli("-a", "--only", "TmpCop/Zero")
      assert_equal 1, code # it still reports what it found before correcting
      assert_equal "a { b: 1 }\n", File.read("components/a.css")
      assert_equal 0, cli("--only", "TmpCop/Zero").first
    end
  ensure
    CSSLinter::Registry.unregister("TmpCop/Zero")
    CSSLinter::Cops.send(:remove_const, :TmpCop)
  end

  def test_legacy_config_list_changes_the_message
    with_project({ "components/content.css" => "a { b: c !important }\n" }, config: "legacy: [components/content.css]\n") do
      _, out, = cli
      assert_match(/content.css:1  b: !important$/, out)
    end
  end

  def test_all_cops_exclude_skips_the_file_in_a_run
    with_project({ "legacy/a.css" => "}\n", "components/b.css" => "a{}\n" }, config: "AllCops:\n  Exclude: ['legacy/**/*']\n") do
      code, out, = cli
      assert_equal 0, code, out
    end
  end
end
