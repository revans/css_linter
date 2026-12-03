# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The own config loader is checked against RuboCop's ConfigLoader (the oracle) on the shapes that matter: inherit_from
# chains, inherit_mode merge/override, Include/Exclude made absolute, ERB. RuboCop is loaded here only.
# (RuboCop only accepts its own cop names, so the fixtures use real RuboCop cops; our loader does not look at the names.)
class ConfigOracleTest < Minitest::Test
  def setup
    require "rubocop"
    @dir = Dir.mktmpdir
  end

  def teardown = FileUtils.remove_entry(@dir)

  def write(rel, text)
    path = File.join(@dir, rel)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, text)
    path
  end

  # RuboCop's ConfigLoader works against the process's current directory; its result is a Hash with the same keys we keep.
  def oracle(path)
    RuboCop::PathUtil.reset_pwd
    Dir.chdir(@dir) { RuboCop::ConfigLoader.load_file(path).to_h }.reject { |k, _| %w[inherit_from inherit_mode].include?(k) }
  end

  def ours(path) = CSSLinter::Config.read(path).reject { |k, _| %w[inherit_from inherit_mode].include?(k) }

  def assert_same_as_rubocop(path)
    assert_equal oracle(path), ours(path)
  end

  def test_single_file_with_globs
    p = write("a.yml", "Style/Alias:\n  Enabled: false\n  Exclude:\n    - 'vendor/**/*'\nAllCops:\n  Exclude: ['tmp/**']\n")
    assert_same_as_rubocop(p)
  end

  def test_inherit_from_chain_later_wins_and_lists_replace
    write("base.yml", "Style/Alias:\n  Exclude: ['a/**']\n  Enabled: true\nLayout/LineLength:\n  Enabled: false\n")
    write("mid.yml", "inherit_from: base.yml\nStyle/Alias:\n  Exclude: ['b/**']\n")
    p = write("top.yml", "inherit_from:\n  - mid.yml\nLayout/LineLength:\n  Enabled: true\n")
    assert_same_as_rubocop(p)
    assert_equal [File.join(@dir, "b/**")], ours(p).dig("Style/Alias", "Exclude")
  end

  def test_inherit_mode_merge_at_top_and_per_cop
    write("base.yml", "Style/Alias:\n  Exclude: ['a/**']\nLayout/LineLength:\n  Exclude: ['x/**']\n")
    p = write("top.yml", "inherit_from: base.yml\ninherit_mode:\n  merge:\n    - Exclude\nStyle/Alias:\n  Exclude: ['b/**']\nLayout/LineLength:\n  inherit_mode:\n    override:\n      - Exclude\n  Exclude: ['y/**']\n")
    assert_same_as_rubocop(p)
    assert_equal [File.join(@dir, "a/**"), File.join(@dir, "b/**")], ours(p).dig("Style/Alias", "Exclude")
    assert_equal [File.join(@dir, "y/**")], ours(p).dig("Layout/LineLength", "Exclude")
  end

  def test_relative_to_the_file_that_wrote_the_glob
    write("conf/base.yml", "Style/Alias:\n  Exclude: ['gen/**']\n")
    p = write("top.yml", "inherit_from: conf/base.yml\n")
    # A deliberate difference: RuboCop resolves a non-dot config's globs against the current directory (here, the top
    # file's folder); we resolve them against the file that wrote them, so moving a base file keeps its meaning.
    assert_equal [File.join(@dir, "conf/gen/**")], ours(p).dig("Style/Alias", "Exclude")
  end

  def test_erb
    p = write("erb.yml", "Style/Alias:\n  Enabled: <%= 1 + 1 == 2 %>\n")
    assert_same_as_rubocop(p)
  end

  def test_a_loop_is_an_error_not_a_hang
    write("a.yml", "inherit_from: b.yml\n")
    p = write("b.yml", "inherit_from: a.yml\n")
    assert_raises(CSSLinter::ConfigError) { CSSLinter::Config.read(p) }
  end

  def test_missing_inherited_file_is_an_error
    p = write("a.yml", "inherit_from: nope.yml\n")
    assert_raises(CSSLinter::ConfigError) { CSSLinter::Config.read(p) }
  end
end
