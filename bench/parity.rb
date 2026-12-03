# Compares the old bin/design-system-check with css_linter, rule by rule, on a real project.
#   ruby bench/parity.rb PROJECT_DIR ROOT_RELATIVE_TO_PROJECT [cop ...]
# Prints, per ported cop: counts, and every finding only one side reports (first 8), so each difference can be
# classified (old tool bug / new cop bug / intended change) and given a fixture. Read-only on the project.
require "open3"
require "pathname"

# The old script was removed from the team repo (3dadd68): `git show 3dadd68^:bin/design-system-check > FILE`, then OLD_CHECK=FILE.
OLD = ENV["OLD_CHECK"] || File.expand_path("../../agentic-teams/teams/agentic-design-team/bin/design-system-check", __dir__)
NEW = File.expand_path("../exe/css_linter", __dir__)
MAP = { "important" => "Style/Important", "plain-value" => "Tokens/PlainValue", "breakpoint" => "Responsive/Breakpoint",
        "layer-statement" => "Structure/ManifestOnly", "import" => "Structure/ManifestOnly", "parse" => "Lint/Syntax",
        "file-name" => "Structure/StylesheetName", "header" => "Structure/HeaderComment", "sections" => "Structure/Sections",
        "section-content" => "Structure/SectionContent", "tokens-section" => "Tokens/Section",
        "undefined-token" => "Tokens/Undefined", "custom-property" => "Tokens/Declaration", "restyles-component" => "Structure/NoRestyle",
        "index-entry" => "Structure/ComponentIndex", "legacy-file" => "Structure/LegacyFile",
        "nesting" => "Nesting/AmpersandJoined", "bem" => "Naming/Bem", "abbreviation" => "Naming/Abbreviation",
        "state-modifier" => "Naming/StateModifier", "block-name" => "Naming/BlockMatchesFile", "page-root" => "Structure/PageRoot" }.freeze

project, root, *only = ARGV
abort "usage: parity.rb PROJECT ROOT [cop ...]" unless project && root
only = MAP.values.uniq if only.empty?

def parse(text, strip_root, mapper)
  rule = nil
  rows = []
  text.each_line(chomp: true) do |l|
    if (m = l.match(/\A(\S+\.css): (\S+) (\d+)/))
      rule = mapper.call(m[2])
    elsif (m = l.match(/\A  (\S+\.css):(\d+)  (.*)\z/)) && rule
      file = m[1].delete_prefix(strip_root)
      msg = m[3].strip
      rows << [rule == "Structure/Sections" && msg.start_with?("rule before the first section marker") ? "Structure/RuleOutsideSection" : rule, file, m[2].to_i, msg]
    end
  end
  rows
end

old_out, = Open3.capture2e(RbConfig.ruby, OLD, "--all", chdir: project)
new_out, = Open3.capture2e(RbConfig.ruby, NEW, "--root", root, "--only", only.join(","), "--all", chdir: project)
abort "css_linter did not run:\n#{new_out[0, 400]}" if new_out.include?("css_linter: config") || new_out.match?(/\A\s*\z/)
abort "css_linter reported internal errors:\n#{new_out.lines.grep(/internal error/).first(3).join}" if new_out.include?("internal error in")
prefix = "#{root.chomp('/')}/"
old = parse(old_out, "", ->(r) { MAP[r] }).select { |r, *| only.include?(r) }
new = parse(new_out, prefix, ->(r) { r }).select { |r, *| only.include?(r) }
# the new tool also repeats the cop name in its message; strip it for comparison
new = new.map { |r, f, l, m| [r, f, l, m.delete_prefix("#{r}: ")] }

only.each do |cop|
  o = old.select { |r, *| r == cop }.map { |_, *x| x }
  n = new.select { |r, *| r == cop }.map { |_, *x| x }
  oc = o.tally
  nc = n.tally
  only_old = (oc.keys | nc.keys).flat_map { |k| Array.new([oc[k].to_i - nc[k].to_i, 0].max, k) }
  only_new = (oc.keys | nc.keys).flat_map { |k| Array.new([nc[k].to_i - oc[k].to_i, 0].max, k) }
  # Same messages per file, ignoring line numbers: the old tool reports the line a declaration starts on, we report
  # the line of the offending literal itself.
  by_file = ->(rows) { rows.map { |f, _l, m| [f, m] }.tally }
  same_ignoring_lines = by_file.(o) == by_file.(n)
  puts "== #{cop}: old #{o.size}, new #{n.size}, only old #{only_old.size}, only new #{only_new.size}#{only_old.empty? && only_new.empty? ? '  IDENTICAL' : ''}#{same_ignoring_lines && !(only_old.empty? && only_new.empty?) ? '  (same findings per file when line numbers are ignored)' : ''}"
  only_old.first(8).each { |f, l, m| puts "   old only  #{f}:#{l}  #{m}" }
  only_new.first(8).each { |f, l, m| puts "   new only  #{f}:#{l}  #{m}" }
end
