# frozen_string_literal: true

require "optparse"

module CSSLinter
  # css_linter [options] [paths]. Exit 0: nothing found. 1: findings. 2: the tool could not run (bad config, bad flag).
  class CLI
    def initialize(argv, out: $stdout, err: $stderr)
      @argv = argv
      @out = out
      @err = err
    end

    def run
      options = parse(@argv)
      return 0 if options == :done
      return migrate(options[:migrate]) if options[:migrate]

      config = Config.load(options[:config] || Config.discover)
      config = override_root(config, options[:root]) if options[:root]
      return list_cops(config) if options[:list]

      formatter = build_formatter(options[:format], options[:all])
      runner = Runner.new(config, paths: options[:paths], only: options[:only], autocorrect: options[:autocorrect], formatter: formatter,
                                  baseline_path: options[:baseline], write_baseline: options[:write_baseline], ratchet: options[:ratchet], overlay_dir: options[:overlay])
      result = runner.run
      return recorded(result, options[:format]) if result.message

      @err.puts "corrected: #{result.corrected.join(', ')}" unless result.corrected.empty?
      result.failed? ? 1 : 0
    rescue ConfigError, Baseline::Invalid, OptionParser::ParseError => e
      @err.puts "css_linter: #{e.message}"
      @out.puts JSON.generate({ status: "failed", detail: e.message }) if @argv.include?("agent") || @argv.each_cons(2).any? { |a, b| a == "--format" && b == "agent" }
      2
    end

    private

    def parse(argv)
      options = { paths: [], format: "agent" }
      parser = OptionParser.new do |o|
        o.banner = "Usage: css_linter [options] [paths]"
        o.on("-c", "--config FILE", "config file (default: .css_linter.yml found upwards from here)") { |v| options[:config] = v }
        o.on("--root DIR", "stylesheet root, overriding the config's `root`") { |v| options[:root] = v }
        o.on("-f", "--format NAME", "agent (default), simple, progress, clang, emacs, json, github, sarif, files, quiet, tap, worst") { |v| options[:format] = v }
        o.on("--only COPS", "comma-separated cop names") { |v| options[:only] = v.split(",") }
        o.on("--baseline FILE", "baseline file (default: .css_linter_baseline.json next to the config)") { |v| options[:baseline] = v }
        o.on("--write-baseline", "record today's counts as the baseline (never overwrites one)") { options[:write_baseline] = true }
        o.on("--ratchet", "lower the baseline where today's count is lower; never raises it") { options[:ratchet] = true }
        o.on("--overlay DIR", "check a folder of proposed files against the real system, reported against zero") { |v| options[:overlay] = v }
        o.on("-a", "--autocorrect", "apply safe corrections") { options[:autocorrect] = true }
        o.on("--all", "do not truncate the agent report at 15 findings per file") { options[:all] = true }
        o.on("--list-cops", "list the cops and whether they are enabled") { options[:list] = true }
        o.on("--migrate-check-json FILE", "print the .css_linter.yml that says what the design team's check.json says (writes nothing)") { |v| options[:migrate] = v }
        o.on("-v", "--version") { @out.puts "css_linter #{VERSION}"; options = :done }
      end
      parser.parse!(argv)
      return options if options == :done
      options[:paths] = argv
      options
    end

    def override_root(config, root)
      Config.new(config.instance_variable_get(:@hash).merge("root" => File.expand_path(root)), config.path, config.dir)
    end

    def recorded(result, format)
      if format == "agent"
        @out.puts JSON.generate({ status: "ok", detail: result.message, counted: result.counted })
      else
        @out.puts result.message
      end
      0
    end

    def migrate(path)
      raise ConfigError, "no such file: #{path}" unless File.file?(path)

      check = JSON.parse(File.read(path))
      yaml = +"# From #{File.basename(path)}. Put this in .css_linter.yml next to the design system's parent.\nroot: .\n"
      %w[legacy unloaded].each { |k| yaml << "#{k}:\n#{Array(check[k]).map { |g| "  - #{g.to_json}\n" }.join}" unless Array(check[k]).empty? }
      yaml << "Naming/Abbreviation:\n  AdditionalWords:\n#{Array(check['abbreviations']).map { |w| "    - #{w.to_json}\n" }.join}" unless Array(check["abbreviations"]).empty?
      known = %w[legacy unloaded abbreviations]
      (check.keys - known).each { |k| @err.puts "css_linter: check.json key `#{k}` has no equivalent and was left out" }
      @out.puts yaml
      0
    rescue JSON::ParserError => e
      raise ConfigError, "#{path} is not valid JSON: #{e.message[0, 80]}"
    end

    def list_cops(config)
      Registry.names.each { |n| @out.puts "#{n}#{config.enabled?(n) ? '' : ' (disabled)'}" }
      0
    end

    def build_formatter(name, show_all)
      if name == "agent"
        Formatters::Agent.new(@out).tap { |f| f.show_all = show_all }
      else
        require "rubocop" # only RuboCop's own formats need it (about 130 ms), the agent format does not
        set = RuboCop::Formatter::FormatterSet.new
        begin
          # FormatterSet#add_formatter always writes to $stdout; build the formatter ourselves so it writes to @out.
          set << set.send(:formatter_class, name).new(@out)
        rescue RuntimeError => e
          raise ConfigError, "unknown format `#{name}` (#{e.message})"
        end
        set
      end
    end
  end
end
