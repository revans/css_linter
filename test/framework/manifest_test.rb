# frozen_string_literal: true

require_relative "../test_helper"
require "tmpdir"
require "fileutils"
require "stringio"

# design-system-manifest, ported from the design team's tool. The team's own manifest tests, written against the
# old script, are run against this one too (see PHASE5.md).
class ManifestTest < Minitest::Test
  def with_html
    Dir.mktmpdir("manifest_test") do |dir|
      yield dir, File.join(dir, "design_system")
    end
  end

  def put(root, rel, text)
    path = File.join(root, rel)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, text)
  end

  def manifest(dir, *args)
    out = StringIO.new
    code = CSSLinter::Manifest.run(["--dir", dir, *args], out: out)
    [JSON.parse(out.string.lines.last), code]
  end

  def seed(root)
    put(root, "core/tokens.css", ":root {}\n")
    put(root, "core/base.css", "html {}\n")
    put(root, "core/forms.css", ".form {}\n")
    put(root, "core/layouts/app.css", ".app {}\n")
  end

  def test_declares_the_layers_once_and_imports_each_file_in_its_layer
    with_html do |dir, root|
      seed(root)
      put(root, "components/card.css", ".card {}\n")
      put(root, "pages/home.css", ".h {}\n")
      put(root, "walkthrough/old.css", ".a {}\n")
      info, code = manifest(dir)
      assert_equal 0, code, info.inspect
      css = File.read(File.join(root, "index.css"))
      assert_includes css, "@layer legacy, reset, tokens, base, layout, components, pages;"
      assert_includes css, '@import url("core/tokens.css") layer(tokens);'
      assert_includes css, '@import url("core/forms.css") layer(components);'
      assert_includes css, '@import url("components/card.css") layer(components);'
      assert_includes css, '@import url("pages/home.css") layer(pages);'
      assert_includes css, '@import url("walkthrough/old.css") layer(legacy);'
      assert css.index("layer(legacy)") < css.index("layer(tokens)")
    end
  end

  def test_check_notices_a_new_file
    with_html do |dir, root|
      seed(root)
      manifest(dir)
      assert_equal 0, manifest(dir, "--check")[1]
      put(root, "components/card.css", ".card {}\n")
      info, code = manifest(dir, "--check")
      assert_equal 1, code
      assert_includes info["detail"], "out of date"
      assert info["stale"]
    end
  end

  def test_check_says_when_the_file_is_missing_or_was_not_written_by_the_tool
    with_html do |dir, root|
      seed(root)
      assert_includes manifest(dir, "--check")[0]["detail"], "does not exist"
      File.write(File.join(root, "index.css"), "@import url(\"core/tokens.css\");\n")
      assert_includes manifest(dir, "--check")[0]["detail"], "was not written by this tool"
    end
  end

  def test_keeps_text_outside_its_markers
    with_html do |dir, root|
      seed(root)
      manifest(dir)
      path = File.join(root, "index.css")
      File.write(path, "/* my header */\n" + File.read(path) + ".extra { margin: 0; }\n")
      put(root, "components/card.css", ".card {}\n")
      manifest(dir)
      css = File.read(path)
      assert css.start_with?("/* my header */\n")
      assert css.end_with?(".extra { margin: 0; }\n")
      assert_includes css, "components/card.css"
    end
  end

  def test_refuses_to_replace_a_file_it_did_not_write
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "app/assets/stylesheets/design_system"))
      File.write(File.join(dir, "app/assets/stylesheets/application.css"), "@import url(\"design_system/a.css\");\n")
      info, code = manifest(dir)
      assert_equal 1, code
      assert_includes info["detail"], "--force"
    end
  end

  def test_adopting_a_manifest_keeps_its_order_and_does_not_load_files_it_did_not_load
    Dir.mktmpdir do |dir|
      root = File.join(dir, "app/assets/stylesheets")
      put(root, "design_system/b.css", ".b {}\n")
      put(root, "design_system/a.css", ".a {}\n")
      put(root, "design_system/walkthrough/preview.css", ".p {}\n")
      File.write(File.join(root, "application.css"), "@import url(\"design_system/b.css\");\n@import url(\"design_system/a.css\");\n")

      info, code = manifest(dir, "--force")
      assert_equal 1, code
      assert_includes info["detail"], "walkthrough/preview.css"
      assert_includes info["detail"], "Nothing was written"

      File.write(File.join(root, "design_system/check.json"), JSON.generate("unloaded" => ["walkthrough/*.css"]))
      info, code = manifest(dir, "--force")
      assert_equal 0, code, info.inspect
      css = File.read(File.join(root, "application.css"))
      assert css.index("design_system/b.css") < css.index("design_system/a.css"), "the old order is kept"
      refute_includes css, "preview.css"
    end
  end

  def test_files_listed_as_legacy_go_in_the_legacy_layer
    with_html do |dir, root|
      seed(root)
      put(root, "components/content.css", ".c {}\n")
      put(root, "check.json", JSON.generate("legacy" => ["components/content.css"]))
      info, = manifest(dir)
      assert_includes info["detail"], "legacy 1"
    end
  end

  def test_errors_are_json
    Dir.mktmpdir do |dir|
      assert_match(/no design system found/, manifest(dir)[0]["detail"])
      assert_match(/unknown argument --nope/, manifest(dir, "--nope")[0]["detail"])
    end
  end

  def test_the_check_report_includes_a_manifest_finding_when_it_is_stale
    with_html do |dir, root|
      seed(root)
      out = StringIO.new
      CSSLinter::Compat::DesignSystemCheck.new(["--dir", dir, "--all"], out: out).run
      assert_includes out.string, "index.css: manifest 1"
      assert_includes out.string, "does not exist: run design-system-manifest"
    end
  end
end
