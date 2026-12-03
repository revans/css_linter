# frozen_string_literal: true

require_relative "../test_helper"
require "tmpdir"
require "fileutils"
require "stringio"

# `css_linter --write-baseline | --ratchet | --overlay`: the native CLI's baseline, keyed by cop name.
class NativeBaselineTest < Minitest::Test
  # Only Style/Important and Tokens/PlainValue are on, so the fixtures stay small.
  CONFIG = "root: .\nlegacy: [old/*.css]\n" + (CSSLinter::Registry.names - %w[Style/Important Tokens/PlainValue]).map { |n| "#{n}:\n  Enabled: false\n" }.join

  def with_project(files)
    Dir.mktmpdir("native_baseline") do |dir|
      File.write(File.join(dir, ".css_linter.yml"), CONFIG)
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

  def baseline(dir) = JSON.parse(File.read(File.join(dir, ".css_linter_baseline.json")))["counts"]
  def last(out) = JSON.parse(out.lines.last)

  OLD = "a { padding: 4px; margin: 5px; }\nb { color: var(--x) }\n"

  def test_write_baseline_records_counts_per_cop_and_file_and_never_overwrites
    with_project("old/x.css" => OLD) do |dir|
      code, out, = cli("--write-baseline")
      assert_equal 0, code
      assert_equal "ok", last(out)["status"]
      counts = baseline(dir)
      assert_equal 2, counts["Tokens/PlainValue"]["old/x.css"]
      assert_equal 2, counts["Structure/LegacyRuleCount"]["old/x.css"]
      code, _, err = cli("--write-baseline")
      assert_equal 2, code
      assert_match(/already exists/, err)
    end
  end

  def test_a_run_fails_only_above_the_baseline
    with_project("old/x.css" => OLD) do |dir|
      assert_equal 1, cli.first
      cli("--write-baseline")
      code, out, = cli
      assert_equal 0, code
      assert_equal 0, last(out)["over"]
      assert_match(/nothing above the baseline \(4 counted, 0 lowerable\)/, last(out)["detail"])

      File.write(File.join(dir, "old/x.css"), OLD.sub("margin: 5px;", "margin: 5px; gap: 6px;"))
      code, out, = cli("--all")
      assert_equal 1, code
      assert_includes out, "old/x.css: Tokens/PlainValue 3 (baseline 2)"
      assert_includes out, "padding: 4px"
      assert_equal 1, last(out)["over"]
    end
  end

  def test_a_new_rule_in_a_legacy_file_fails_through_the_rule_count
    with_project("old/x.css" => OLD) do |dir|
      cli("--write-baseline")
      File.write(File.join(dir, "old/x.css"), OLD + "c { margin: var(--y) }\n")
      code, out, = cli
      assert_equal 1, code
      assert_includes out, "3 style rules, baseline 2: rules were added to a legacy file"
    end
  end

  def test_ratchet_lowers_and_never_raises
    with_project("old/x.css" => OLD) do |dir|
      cli("--write-baseline")
      File.write(File.join(dir, "old/x.css"), "a { padding: 4px; }\nb { color: var(--x) }\n")
      out = cli.then { |_, o, _| o }
      assert_includes out, "can be lowered by 1"
      code, out, = cli("--ratchet")
      assert_equal 0, code
      assert_match(/baseline lowered by 1/, last(out)["detail"])
      assert_equal 1, baseline(dir)["Tokens/PlainValue"]["old/x.css"]

      File.write(File.join(dir, "old/x.css"), "a { padding: 4px; margin: 5px; gap: 6px; }\nb { color: var(--x) }\n")
      cli("--ratchet")
      assert_equal 1, baseline(dir)["Tokens/PlainValue"]["old/x.css"], "ratchet never raises"
    end
  end

  def test_write_and_ratchet_need_a_whole_run
    with_project("old/x.css" => OLD) do
      assert_equal 2, cli("--write-baseline", "old/x.css").first
      assert_equal 2, cli("--ratchet", "--only", "Style/Important").first
      assert_equal 2, cli("--write-baseline", "--ratchet").first
    end
  end

  def test_baseline_file_can_be_named
    with_project("old/x.css" => OLD) do |dir|
      cli("--write-baseline", "--baseline", "mine.json")
      assert File.exist?(File.join(dir, "mine.json"))
      refute File.exist?(File.join(dir, ".css_linter_baseline.json"))
      assert_equal 0, cli("--baseline", "mine.json").first
    end
  end

  def test_a_broken_baseline_is_exit_two
    with_project("old/x.css" => OLD) do |dir|
      File.write(File.join(dir, ".css_linter_baseline.json"), "{")
      code, _, err = cli
      assert_equal 2, code
      assert_match(/not valid JSON/, err)
    end
  end

  def test_other_formats_show_only_places_above_the_baseline
    with_project("old/x.css" => OLD, "old/y.css" => "a { margin: 1px }\n") do |dir|
      cli("--write-baseline")
      File.write(File.join(dir, "old/y.css"), "a { margin: 1px; padding: 2px }\n")
      code, out, = cli("--format", "emacs")
      assert_equal 1, code
      assert_includes out, "old/y.css"
      refute_includes out, "old/x.css"
    end
  end

  def test_overlay_checks_only_the_proposed_files_against_zero_and_leaves_the_project_alone
    with_project("components/card.css" => ".card { margin: 0 }\n", "old/x.css" => OLD) do |dir|
      Dir.mktmpdir do |prop|
        FileUtils.mkdir_p(File.join(prop, "components"))
        File.write(File.join(prop, "components/tab.css"), ".tab { margin: 4px }\n")
        code, out, = cli("--overlay", prop, "--all")
        assert_equal 1, code
        assert_includes out, "checking 1 proposed file, baseline zero"
        assert_includes out, "components/tab.css: Tokens/PlainValue 1"
        refute_includes out, "old/x.css"
        refute File.exist?(File.join(dir, "components/tab.css"))
      end
    end
  end

  def test_overlay_is_clean_when_the_proposal_is_clean
    with_project("components/card.css" => ".card { margin: 0 }\n") do
      Dir.mktmpdir do |prop|
        FileUtils.mkdir_p(File.join(prop, "components"))
        File.write(File.join(prop, "components/tab.css"), ".tab { margin: var(--space) }\n")
        code, out, = cli("--overlay", prop)
        assert_equal 0, code
        assert_equal "ok", last(out)["status"]
      end
    end
  end

  def test_overlay_with_a_components_md_does_not_crash
    with_project("components/card.css" => ".card { margin: 0 }\n") do
      Dir.mktmpdir do |prop|
        FileUtils.mkdir_p(File.join(prop, "components"))
        File.write(File.join(prop, "components/tab.css"), ".tab { margin: var(--space) }\n")
        File.write(File.join(prop, "components.md"), "tab: a tab. Used in: a, b. Not for: c.\n")
        code, out, = cli("--overlay", prop)
        refute_includes out, "internal error"
        assert_includes [0, 1], code
        assert last(out)
      end
    end
  end

  def test_overlay_cannot_be_combined_with_baseline_flags
    with_project({}) do |dir|
      assert_equal 2, cli("--overlay", dir, "--ratchet").first
    end
  end
end
