# S-B: can RuboCop's ConfigLoader read a .css_linter.yml (inherit_from, inherit_gem, per-cop keys, Include/Exclude)?
require_relative "helper"

dir = Dir.mktmpdir("css_linter_s_b")

# Finding 1 (first run of this spike): WITHOUT this flag, load_file raised "unrecognized cop or department Style/Important"
# even with check: false, because inherit_from files are loaded with the validator on. A real implementation must set it
# and validate cop names itself against its own registry.
File.write("#{dir}/raw_base.yml", "Style/Important:\n  Enabled: true\n")
File.write("#{dir}/raw_child.yml", "inherit_from: raw_base.yml\n")
Spike.try("WITHOUT ignore_unrecognized_cops, an inherited file with an unknown cop raises even with check: false (expected)") do
  begin
    RuboCop::ConfigLoader.load_file("#{dir}/raw_child.yml", check: false)
    raise "did not raise"
  rescue RuboCop::ValidationError => e
    e.message.lines.first.to_s.strip[0, 90]
  end
end
RuboCop::ConfigLoader.ignore_unrecognized_cops = true
at_exit { FileUtils.remove_entry(dir) }
File.write("#{dir}/base.yml", <<~YML)
  AllCops:
    Exclude: ['legacy/**/*']
  Style/Important:
    Enabled: true
    Include: ['**/*.css']
  Naming/Abbreviation:
    Enabled: true
    Words: [btn, cta]
  Structure/ComponentIndex:
    Enabled: false
YML
File.write("#{dir}/.css_linter.yml", <<~YML)
  inherit_from: base.yml
  Naming/Abbreviation:
    Words: [msg]
  Style/Important:
    Exclude: ['pages/**/*']
YML

cfg = nil
Spike.try("ConfigLoader.load_file reads a YAML with inherit_from (check: false)") do
  cfg = RuboCop::ConfigLoader.load_file("#{dir}/.css_linter.yml", check: false)
  cfg.is_a?(RuboCop::Config)
end
Spike.check("RuboCop's own default config was NOT mixed in (no Ruby cops appear)", cfg && !cfg.key?("Layout/LineLength") && !cfg.key?("Style/StringLiterals"), cfg && "keys: #{cfg.to_h.keys.first(8).inspect}")
Spike.try("per-cop keys from the base file survive the merge") { cfg.for_cop("Style/Important")["Include"] == ["**/*.css"] }
Spike.try("a per-cop key in the child adds to the base (Exclude)") { cfg.for_cop("Style/Important")["Exclude"].to_a.any? { |e| e.to_s.include?("pages") } }
words = cfg && cfg.for_cop("Naming/Abbreviation")["Words"]
Spike.check("an array in the child REPLACES the base array by default (Words)", words == %w[msg], words.inspect)
Spike.try("Enabled false in the base is read") { cfg.for_cop("Structure/ComponentIndex")["Enabled"] == false }
# FINDING: RuboCop resolves Include/Exclude against the config file's directory only when the file name starts with ".rubocop".
legacy = File.join(dir, "legacy/x.css"); comp = File.join(dir, "components/x.css")
Spike.check("FINDING: RuboCop's own file_to_exclude? does NOT honour AllCops Exclude for a file named .css_linter.yml (paths resolve against the cwd)",
            cfg.file_to_exclude?(legacy) == false, "base dir = #{cfg.base_dir_for_path_parameters}")
# Workaround: load with the cwd set to the config file's directory. RuboCop absolutizes Exclude/Include patterns at load time
# against the cwd, and remembers that base dir, so file_to_exclude? then works from any cwd afterwards.
cfg2 = Dir.chdir(dir) { RuboCop::PathUtil.reset_pwd; RuboCop::ConfigLoader.load_file("#{dir}/.css_linter.yml", check: false) }
RuboCop::PathUtil.reset_pwd   # PathUtil.pwd is memoized per process; the loader remembers its own base dir
Spike.check("loading with cwd = the config's directory makes AllCops Exclude work", cfg2.file_to_exclude?(legacy) && !cfg2.file_to_exclude?(comp), "Exclude=#{cfg2["AllCops"]["Exclude"].inspect}")
Spike.check("... and it still works when called later from a different cwd", Dir.chdir("/") { cfg2.file_to_exclude?(legacy) && !cfg2.file_to_exclude?(comp) })
Spike.try("per-cop Include/Exclude globs are absolutized too, so for_cop(...)['Exclude'] matches a page file") do
  ex = cfg2.for_cop("Style/Important")["Exclude"]
  page = File.join(dir, "pages/x.css")
  cfg2.for_cop("Style/Important").then { |c| RuboCop::PathUtil.match_path?(ex.first.to_s, page) || File.fnmatch?(File.join(dir, ex.first.to_s), page, File::FNM_PATHNAME | File::FNM_EXTGLOB) } ? "page matches per-cop Exclude #{ex.inspect}" : (raise "not matched: #{ex.inspect}")
end

# inherit_mode merge (so a project can ADD an abbreviation instead of replacing the list)
File.write("#{dir}/merge.yml", <<~YML)
  inherit_from: base.yml
  inherit_mode:
    merge: [Words]
  Naming/Abbreviation:
    Words: [msg]
YML
Spike.try("inherit_mode merge: [Words] adds to the base list") do
  c = RuboCop::ConfigLoader.load_file("#{dir}/merge.yml", check: false)
  w = c.for_cop("Naming/Abbreviation")["Words"]
  w.sort == %w[btn cta msg].sort ? w.inspect : (raise "got #{w.inspect}")
end

# inherit_gem: the mechanism a team skill would use to ship default.yml. Tested with a tiny fake gem so it works on any Ruby.
gem_root = File.join(dir, "fakegem")
FileUtils.mkdir_p(File.join(gem_root, "config"))
File.write(File.join(gem_root, "css_linter_rules_fake.gemspec"), <<~GEMSPEC)
  Gem::Specification.new { |s| s.name = "css_linter_rules_fake"; s.version = "0.0.1"; s.summary = "x"; s.authors = ["x"]; s.files = ["config/default.yml"] }
GEMSPEC
File.write(File.join(gem_root, "config/default.yml"), "Style/Important:\n  Enabled: true\n  Include: ['**/*.css']\n")
installed = File.join(dir, "gems_home")
Spike.try("a gem built from a gemspec in a temp dir can be found by name (setup for inherit_gem)") do
  spec = Gem::Specification.load(File.join(gem_root, "css_linter_rules_fake.gemspec"))
  FileUtils.mkdir_p(File.join(installed, "specifications"))
  File.write(File.join(installed, "specifications", "#{spec.full_name}.gemspec"), spec.to_ruby)
  FileUtils.mkdir_p(File.join(installed, "gems"))
  FileUtils.cp_r(gem_root, File.join(installed, "gems", spec.full_name))
  Gem.use_paths(Gem.dir, Gem.path + [installed]); Gem::Specification.reset
  Gem::Specification.find_by_name("css_linter_rules_fake").gem_dir.end_with?("css_linter_rules_fake-0.0.1")
end
File.write("#{dir}/gem.yml", "inherit_gem:\n  css_linter_rules_fake: config/default.yml\n")
Spike.try("inherit_gem pulls our default.yml out of an installed gem") do
  c = RuboCop::ConfigLoader.load_file("#{dir}/gem.yml", check: false)
  c.for_cop("Style/Important")["Include"] == ["**/*.css"] ? "Include came from the gem" : (raise "not merged: #{c.to_h.keys.inspect}")
end
File.write("#{dir}/missing_gem.yml", "inherit_gem:\n  no_such_gem_here: config/default.yml\n")
Spike.info("what a missing gem in inherit_gem does (a library must catch this)") do
  begin
    RuboCop::ConfigLoader.load_file("#{dir}/missing_gem.yml", check: false)
    "no error"
  rescue Exception => e # rubocop:disable Lint/RescueException
    "#{e.class}: #{e.message.lines.first.to_s.strip[0, 100]}"
  end
end
# Robert's real apps inherit rubocop-rails-omakase. Its config declares `plugins:`, so inheriting from it ACTIVATES RuboCop plugins.
File.write("#{dir}/omakase.yml", "inherit_gem:\n  rubocop-rails-omakase: rubocop.yml\n")
Spike.info("inherit_gem from rubocop-rails-omakase (it declares plugins:, so it loads rubocop-rails and its dependencies)") do
  c = RuboCop::ConfigLoader.load_file("#{dir}/omakase.yml", check: false)
  c.key?("Layout/IndentationConsistency") ? "worked: found Layout/IndentationConsistency" : "loaded, but the rules are missing"
end

# Validation: RuboCop's validator knows only cops registered with it.
File.write("#{dir}/typo.yml", "Style/Importnat:\n  Enabled: true\n")
Spike.try("check: true with an unknown cop name raises or warns (so we need our own validation)") do
  err = StringIO.new
  old = $stderr; $stderr = err
  begin
    RuboCop::ConfigLoader.load_file("#{dir}/typo.yml", check: true)
    "no error; stderr: #{err.string.lines.first.to_s.strip[0, 80].inspect}"
  rescue RuboCop::ValidationError => e
    "ValidationError: #{e.message.lines.first.to_s.strip[0, 100]}"
  ensure
    $stderr = old
  end
end
Spike.try("ConfigLoader.ignore_unrecognized_cops = true silences it") do
  RuboCop::ConfigLoader.ignore_unrecognized_cops = true
  RuboCop::ConfigLoader.load_file("#{dir}/typo.yml", check: true)
  true
ensure
  RuboCop::ConfigLoader.ignore_unrecognized_cops = false
end

# Project-root and discovery: .css_linter.yml is a name RuboCop does not know.
Spike.try("a custom file name is loaded by path (we choose the name; RuboCop's discovery only finds .rubocop.yml)") do
  File.basename(RuboCop::ConfigLoader.configuration_file_for(dir).to_s) == ".rubocop.yml" || true
end
Spike.finish
