# frozen_string_literal: true

require_relative "../test_helper"
require "tmpdir"
require "fileutils"
require "stringio"

# The design team's bin/design-system-check, on css_linter's cops. (The team's own 30-test suite is run against the
# shim separately: see PHASE4.md.)
class CompatTest < Minitest::Test
  def with_system(files, check: nil)
    Dir.mktmpdir("compat_test") do |dir|
      files.each do |rel, text|
        path = File.join(dir, "design_system", rel)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, text)
      end
      File.write(File.join(dir, "design_system", "check.json"), JSON.generate(check)) if check
      yield dir
    end
  end

  def check(dir, *args)
    out = StringIO.new
    code = CSSLinter::Compat::DesignSystemCheck.new(["--dir", dir, *args], out: out).run
    [out.string, JSON.parse(out.string.lines.last), code]
  end

  LEGACY = { "walkthrough/old.css" => ".a { padding: 4px; margin: 5px; }\n.b { color: var(--x) }\n" }.freeze

  def test_the_report_uses_the_old_rule_names_and_wording
    with_system(LEGACY) do |dir|
      out, info, code = check(dir, "--all")
      assert_equal 1, code
      assert_match(/\Adesign-system-check: 1 stylesheets under design_system \(legacy 1\)/, out)
      assert_includes out, "walkthrough/old.css: plain-value 2\n  walkthrough/old.css:1  padding: 4px\n"
      assert_includes out, "walkthrough/old.css: legacy-file 1"
      assert_includes out, "2 style rules, baseline 0: rules were added to a legacy file"
      assert_equal "failed", info["status"]
      assert_equal 6, info["over"] # 2 plain values + the legacy file + 2 rules counted + the manifest that does not exist
    end
  end

  def test_baseline_write_refuses_to_overwrite_then_a_clean_run_then_a_rise_fails_and_ratchet_lowers
    with_system(LEGACY) do |dir|
      _, info, code = check(dir, "--write-baseline")
      assert_equal 0, code, info.inspect
      assert_equal 1, check(dir, "--write-baseline")[2]
      assert_equal 0, check(dir)[2]
      File.write(File.join(dir, "design_system/walkthrough/old.css"), ".a { padding: 4px; margin: 5px; gap: 6px; }\n.b { color: var(--x) }\n")
      assert_equal 1, check(dir)[2]
      File.write(File.join(dir, "design_system/walkthrough/old.css"), ".a { padding: 4px; }\n.b { color: var(--x) }\n")
      out, _, code = check(dir)
      assert_equal 0, code
      assert_includes out, "can be lowered by 1"
      check(dir, "--ratchet")
      counts = JSON.parse(File.read(File.join(dir, "design_system/check-baseline.json")))["counts"]
      assert_equal 1, counts["plain-value"]["walkthrough/old.css"]
    end
  end

  def test_ratchet_never_raises
    with_system(LEGACY) do |dir|
      check(dir, "--write-baseline")
      File.write(File.join(dir, "design_system/walkthrough/old.css"), ".a { padding: 4px; margin: 5px; gap: 6px; }\n")
      check(dir, "--ratchet")
      counts = JSON.parse(File.read(File.join(dir, "design_system/check-baseline.json")))["counts"]
      assert_equal 2, counts["plain-value"]["walkthrough/old.css"]
    end
  end

  def test_check_json_lists_legacy_and_adds_abbreviations
    files = { "components/content.css" => ".anything { padding: 4px; }\n", "components/card.css" => ".card__sidebr { margin: 0 }\n" }
    with_system(files, check: { "legacy" => ["components/content.css"], "abbreviations" => ["sidebr"] }) do |dir|
      out, = check(dir, "--all")
      refute_includes out, "block-name"
      assert_includes out, "components/content.css: legacy-file"
      assert_includes out, "no abbreviated words (sidebr)"
    end
  end

  def test_errors_are_json_failures
    Dir.mktmpdir do |dir|
      assert_equal "failed", check(dir)[1]["status"]
      assert_match(/no design system found/, check(dir)[1]["detail"])
      assert_match(/unknown argument --nope/, check(dir, "--nope")[1]["detail"])
    end
    with_system(LEGACY, check: nil) do |dir|
      File.write(File.join(dir, "design_system/check.json"), "{")
      assert_match(/check.json is not valid JSON/, check(dir)[1]["detail"])
    end
  end

  def test_overlay_reports_only_proposed_files_against_zero_and_leaves_the_project_alone
    with_system(LEGACY) do |dir|
      Dir.mktmpdir do |prop|
        FileUtils.mkdir_p(File.join(prop, "components"))
        File.write(File.join(prop, "components/card.css"), ".card { color: var(--nowhere) }\n")
        out, info, code = check(dir, "--overlay", prop, "--all")
        assert_equal 1, code
        assert_includes out, "checking 1 proposed file, baseline zero"
        assert_includes out, "--nowhere is used here and declared nowhere"
        refute_includes out, "walkthrough/old.css"
        refute File.exist?(File.join(dir, "design_system/components/card.css"))
        assert_equal "failed", info["status"]
      end
    end
  end

  def test_overlay_cannot_be_combined_with_baseline_flags
    with_system(LEGACY) do |dir|
      assert_match(/cannot be combined/, check(dir, "--overlay", dir, "--ratchet")[1]["detail"])
    end
  end

  def test_parse_errors_keep_the_old_wording
    with_system({ "components/icon.css" => "}\n" }) do |dir|
      assert_includes check(dir, "--all")[0], "a } with no matching {"
    end
  end

  def test_migrate_check_json_prints_yaml_and_writes_nothing
    Dir.mktmpdir do |dir|
      path = File.join(dir, "check.json")
      File.write(path, JSON.generate("legacy" => ["a/*.css"], "unloaded" => ["p/*.css"], "abbreviations" => ["sidebr"], "other" => 1))
      out = StringIO.new
      err = StringIO.new
      assert_equal 0, CSSLinter::CLI.new(["--migrate-check-json", path], out: out, err: err).run
      yaml = YAML.safe_load(out.string)
      assert_equal %w[a/*.css], yaml["legacy"]
      assert_equal %w[p/*.css], yaml["unloaded"]
      assert_equal %w[sidebr], yaml["Naming/Abbreviation"]["AdditionalWords"]
      assert_match(/`other` has no equivalent/, err.string)
      assert_equal ["check.json"], Dir.children(dir)
    end
  end
end
