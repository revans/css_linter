# S-A: can RuboCop's own formatters print offenses that point into a CSS buffer?
require_relative "helper"

SRC = ".a {\n  color: red !important;\n  content: \"→\"; margin: 0px !important;\n}\n"
buf = Spike.buffer(SRC, File.join(Dir.pwd, "app/assets/stylesheets/a.css"))  # formatters want a path under the cwd, as the CLI passes
offenses = []
SRC.scan(/!important/) do
  m = Regexp.last_match
  offenses << RuboCop::Cop::Offense.new(:convention, Spike.range(buf, m.begin(0), m.end(0)), "Avoid !important.", "Style/Important", :unsupported)
end
Spike.check("built #{offenses.size} RuboCop::Cop::Offense objects on a CSS buffer", offenses.size == 2)
Spike.check("offense line/column read from a CSS range", [offenses[0].line, offenses[0].column, offenses[0].real_column] == [2, 13, 14], offenses.map { |o| [o.line, o.column] }.inspect)

FORMATTERS = {
  "progress" => RuboCop::Formatter::ProgressFormatter, "simple" => RuboCop::Formatter::SimpleTextFormatter,
  "clang" => RuboCop::Formatter::ClangStyleFormatter, "emacs" => RuboCop::Formatter::EmacsStyleFormatter,
  "json" => RuboCop::Formatter::JSONFormatter, "github" => RuboCop::Formatter::GitHubActionsFormatter,
  "junit" => RuboCop::Formatter::JUnitFormatter, "sarif" => RuboCop::Formatter::SARIFFormatter,
  "html" => RuboCop::Formatter::HTMLFormatter, "markdown" => RuboCop::Formatter::MarkdownFormatter,
  "offenses" => RuboCop::Formatter::OffenseCountFormatter, "worst" => RuboCop::Formatter::WorstOffendersFormatter,
  "files" => RuboCop::Formatter::FileListFormatter, "quiet" => RuboCop::Formatter::QuietFormatter,
  "tap" => RuboCop::Formatter::TapFormatter
}.freeze

NEEDS_REGISTRY = %w[offenses].freeze  # calls Registry.global.find_by_cop_name(name).new
FORMATTERS.each do |key, klass|
  next if NEEDS_REGISTRY.include?(key)
  Spike.try("formatter #{key}") do
    io = StringIO.new
    f = klass.new(io, {})
    f.started([buf.name])
    f.file_started(buf.name, {})
    f.file_finished(buf.name, offenses)
    f.finished([buf.name])
    File.write(File.join(__dir__, "out", "formatter-#{key}.txt"), io.string)
    "#{io.string.bytesize} bytes"
  end
end

Spike.try("offense-count formatter FAILS for a cop that is not in RuboCop's registry (expected limitation)") do
  io = StringIO.new
  begin
    f = RuboCop::Formatter::OffenseCountFormatter.new(io, {}); f.started([buf.name]); f.file_finished(buf.name, offenses); f.finished([buf.name])
    raise "unexpectedly worked"
  rescue NoMethodError => e
    "NoMethodError as predicted: #{e.message[0, 50]}"
  end
end
junit = File.read(File.join(__dir__, "out", "formatter-junit.txt"))
Spike.check("JUnit formatter is NOT usable: it lists every RuboCop Ruby cop, none of ours", junit.scan("<testcase").size > 100 && !junit.include?("Style/Important"), "#{junit.scan('<testcase').size} testcases, ours: #{junit.include?('Style/Important')}")
md = File.read(File.join(__dir__, "out", "formatter-markdown.txt"))
Spike.check("markdown formatter is branded 'RuboCop Inspection Report' and fences CSS as rb (cosmetic)", md.include?("RuboCop Inspection Report") && md.include?("```rb"), nil)
sarif = JSON.parse(File.read(File.join(__dir__, "out", "formatter-sarif.txt"))) rescue nil
Spike.check("SARIF has our rule id and a CSS region (rule description is just the cop name)", sarif && sarif.dig("runs", 0, "results", 0, "locations", 0, "physicalLocation", "region", "startLine") == 2, nil)

# The two a person reads most. Look, don't just count.
simple = File.read(File.join(__dir__, "out", "formatter-simple.txt"))
Spike.check("simple output names the file, line, column and message", simple.include?("a.css ==") && simple.include?("2: 14") && simple.include?("Avoid !important."), simple.lines[2].to_s.strip)
Spike.check("FINDING: simple output does NOT print the cop name; our commissioner must put it in the message (RuboCop's Cop::Base does this)", !simple.include?("Style/Important"), nil)
json = JSON.parse(File.read(File.join(__dir__, "out", "formatter-json.txt"))) rescue nil
loc = json && json.dig("files", 0, "offenses", 0, "location")
Spike.check("json output has a start/last line and column for the CSS range", loc && loc["start_line"] == 2 && loc["start_column"] == 14, loc.inspect)
clang = File.read(File.join(__dir__, "out", "formatter-clang.txt"))
Spike.check("clang output shows the offending CSS source line and a caret underline", clang.include?("color: red !important;") && clang.include?("^"), nil)

# Does FormatterSet (what a CLI would use for --format a --format b -o file) work?
Spike.try("FormatterSet with two formatters, one to a file") do
  path = File.join(__dir__, "out", "formatterset.json")
  set = RuboCop::Formatter::FormatterSet.new({})
  set.add_formatter("simple")        # stdout
  set.add_formatter("json", path)    # file
  $stdout.flush
  set.started([buf.name]); set.file_started(buf.name, {}); set.file_finished(buf.name, offenses); set.finished([buf.name])
  set.close_output_files
  File.exist?(path) && File.size(path) > 0
end

# A custom formatter for the design team's agents: the JSON last line. RuboCop::Formatter::BaseFormatter is the base.
Spike.try("a custom formatter subclassing BaseFormatter prints the one-line JSON contract") do
  agent = Class.new(RuboCop::Formatter::BaseFormatter) do
    def started(_files) = @count = 0
    def file_finished(_file, offenses) = @count += offenses.size
    def finished(files)
      output.puts JSON.generate({ status: @count.zero? ? "ok" : "failed", detail: "#{@count} findings in #{files.size} files", over: @count })
    end
  end
  io = StringIO.new
  f = agent.new(io); f.started([buf.name]); f.file_finished(buf.name, offenses); f.finished([buf.name])
  JSON.parse(io.string.lines.last)["status"] == "failed"
end
Spike.finish
