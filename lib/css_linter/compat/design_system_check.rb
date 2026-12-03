# frozen_string_literal: true

require "pathname"
require "tmpdir"
require "fileutils"

module CSSLinter
  module Compat
    # The command line of the design team's `bin/design-system-check`, run on css_linter's cops: the same flags, the
    # same report, the same rule names, the same `check.json` and `check-baseline.json`, the same last JSON line and
    # exit status (0 ok, 1 failed). So a script or a skill that calls the old tool can call this instead.
    #
    #   bin/design-system-check [--dir PROJECT] [--root DIR] [--overlay PROPOSED_DIR] [--write-baseline | --ratchet] [--all]
    class DesignSystemCheck
      PROPOSED_TOKENS = "proposed/core/tokens.css"

      # New cop name => the old rule name. Cops not listed keep their own name.
      RULES = {
        "Style/Important" => "important", "Tokens/PlainValue" => "plain-value", "Responsive/Breakpoint" => "breakpoint",
        "Structure/ManifestOnly" => nil, # layer-statement or import, from the message
        "Nesting/AmpersandJoined" => "nesting", "Naming/Bem" => "bem", "Naming/Abbreviation" => "abbreviation",
        "Naming/StateModifier" => "state-modifier", "Naming/BlockMatchesFile" => "block-name", "Structure/PageRoot" => "page-root",
        "Structure/StylesheetName" => "file-name", "Structure/HeaderComment" => "header", "Structure/Sections" => "sections",
        "Structure/RuleOutsideSection" => "sections", "Structure/SectionContent" => "section-content", "Tokens/Section" => "tokens-section",
        "Tokens/Undefined" => "undefined-token", "Tokens/Declaration" => "custom-property", "Structure/NoRestyle" => "restyles-component",
        "Structure/ComponentIndex" => "index-entry", "Structure/LegacyFile" => "legacy-file", "Lint/Syntax" => "parse"
      }.freeze

      # What the old reader said for the things it could read as an error; the new reader's wording differs.
      PARSE_TEXT = [
        [/\Aunclosed `\{`/, "a { is never closed"], [/\Astray `\}`/, "a } with no matching {"],
        [/\Aunclosed comment/, "a comment is never closed"], [/\Anot a declaration/, "not a declaration"]
      ].freeze

      class Finish < StandardError
        attr_reader :status, :detail, :extra

        def initialize(status, detail, extra = {})
          super(detail)
          @status = status
          @detail = detail
          @extra = extra
        end
      end

      def initialize(argv, out: $stdout)
        @argv = argv
        @out = out
        @cleanup = []
      end

      def run
        execute
        0
      rescue Finish => e
        @out.puts JSON.generate({ status: e.status, detail: e.detail }.merge(e.extra))
        e.status == "ok" ? 0 : 1
      ensure
        @cleanup.each { |d| FileUtils.remove_entry(d) if File.exist?(d) }
      end

      private

      def finish(status, detail, extra = {}) = raise(Finish.new(status, detail, extra))

      def parse_args
        args = { "dir" => Dir.pwd }
        i = 0
        while i < @argv.length
          case @argv[i]
          when "--dir" then args["dir"] = @argv[i + 1]; i += 2
          when "--root" then args["root"] = @argv[i + 1]; i += 2
          when "--write-baseline" then args["write-baseline"] = true; i += 1
          when "--ratchet" then args["ratchet"] = true; i += 1
          when "--all" then args["all"] = true; i += 1
          when "--overlay" then args["overlay"] = @argv[i + 1]; i += 2
          else finish("failed", "unknown argument #{@argv[i]}")
          end
        end
        args
      end

      def execute
        args = parse_args
        dir = File.expand_path(args["dir"])
        finish("failed", "#{dir} does not exist") unless Dir.exist?(dir)
        root = locate(dir, args)
        check = read_check_json(root)
        real_root = root
        manifest_path = File.basename(File.dirname(root)) == "stylesheets" ? File.expand_path("../application.css", root) : File.join(root, "index.css")

        overlay = args["overlay"] ? build_overlay(dir, root, args) : nil
        root = overlay.work if overlay

        legacy_globs = Array(check["legacy"]) + Array(check["unloaded"])
        config = Config.from_hash({ "root" => root, "legacy" => Array(check["legacy"]), "unloaded" => Array(check["unloaded"]),
                                    "Naming/Abbreviation" => { "AdditionalWords" => Array(check["abbreviations"]) } }, dir)
        files = Dir.glob("**/*.css", base: root).sort.reject { |rel| rel.split("/").any? { |p| p.start_with?(".") } }
        files.reject! { |rel| File.expand_path(File.join(root, rel)) == manifest_path }

        sources = {}
        files.each do |rel|
          kind = FileKind.for(rel, legacy_globs)
          sources[rel] = ProcessedSource.new(File.read(File.join(root, rel), encoding: "UTF-8", invalid: :replace, undef: :replace), path: File.join(root, rel), rel: rel, kind: kind)
        end
        if overlay&.proposed_tokens
          files << PROPOSED_TOKENS
          sources[PROPOSED_TOKENS] = ProcessedSource.new(overlay.proposed_tokens, path: File.join(root, PROPOSED_TOKENS), rel: PROPOSED_TOKENS, kind: :tokens, proposed: true)
          overlay.files << PROPOSED_TOKENS
        end

        index = (File.exist?(File.join(root, "components.md")) ? File.read(File.join(root, "components.md")) : "") + "\n" + (overlay&.index_text || "")
        project = Project.new(sources, index_text: index, unloaded: Array(check["unloaded"]))
        findings = investigate(sources, config, project)
        findings.concat(manifest_findings(dir, root, manifest_path, args)) unless overlay

        legacy_counts = sources.select { |_, s| s.kind == :legacy }.to_h { |rel, s| [rel, s.ast.each_descendant(:rule).count] }
        if overlay
          findings.select! { |_rule, file, *| overlay.files.include?(file) }
          legacy_counts.select! { |file, _| overlay.files.include?(file) }
        end

        counts = Hash.new { |h, k| h[k] = Hash.new(0) }
        findings.each { |rule, file, _line, _msg| counts[rule][file] += 1 }
        legacy_counts.each { |rel, n| counts["legacy-rules"][rel] = n if n.positive? }
        counts = counts.sort.to_h { |rule, per_file| [rule, per_file.sort.to_h] }

        baseline_path = File.join(root, "check-baseline.json")
        baseline = (args["overlay"] ? Baseline.new : read_baseline(baseline_path))
        write_or_ratchet(args, baseline_path, baseline, counts)
        report(args, dir, real_root, files, sources, overlay, findings, counts, baseline)
      end

      def locate(dir, args)
        rails_root = File.join(dir, "app", "assets", "stylesheets", "design_system")
        html_root = File.join(dir, "design_system")
        root = if args["root"] then File.expand_path(args["root"], dir)
               elsif Dir.exist?(rails_root) then rails_root
               elsif Dir.exist?(html_root) then html_root
               end
        finish("failed", "no design system found under #{dir} (looked for app/assets/stylesheets/design_system and design_system)") unless root && Dir.exist?(root)
        root
      end

      def read_check_json(root)
        path = File.join(root, "check.json")
        return {} unless File.exist?(path)

        JSON.parse(File.read(path))
      rescue JSON::ParserError => e
        finish("failed", "#{path} is not valid JSON: #{e.message[0, 80]}")
      end

      def read_baseline(path) = Baseline.read(path)
      Overlay = Struct.new(:work, :files, :proposed_tokens, :index_text)

      def build_overlay(dir, root, args)
        finish("failed", "--overlay cannot be combined with --write-baseline or --ratchet") if args["write-baseline"] || args["ratchet"]
        overlay_dir = File.expand_path(args["overlay"], dir)
        finish("failed", "#{overlay_dir} does not exist") unless Dir.exist?(overlay_dir)
        work = Dir.mktmpdir("design-system-check")
        @cleanup << work
        FileUtils.cp_r(File.join(root, "."), work)
        ov = Overlay.new(work, [], nil, "")
        Dir.glob("**/*", base: overlay_dir).sort.each do |rel|
          full = File.join(overlay_dir, rel)
          next unless File.file?(full)
          next if rel.split("/").any? { |part| part.start_with?(".") }

          if rel == "core/tokens.css" then ov.proposed_tokens = File.read(full)
          elsif rel == "components.md" then ov.index_text = File.read(full)
          elsif rel.end_with?(".css")
            FileUtils.mkdir_p(File.dirname(File.join(work, rel)))
            FileUtils.cp(full, File.join(work, rel))
            ov.files << rel
          end
        end
        ov
      end

      # [[old rule, file, line, message], ...]
      def investigate(sources, config, project)
        commissioner = Commissioner.new(config, cop_classes: Registry.all, project: project)
        rows = []
        sources.each do |rel, source|
          commissioner.investigate(source, autocorrect: false).each do |o|
            rows << [rule_of(o), rel, o.line, message_of(o)]
          end
          commissioner.errors.each { |e| finish("failed", "internal error in #{e.cop_name} on #{rel}: #{e.error.class}: #{e.error.message}") }
        end
        rows
      end

      def rule_of(offense)
        cop = offense.cop_name
        return (offense.message.include?("@import") ? "import" : "layer-statement") if cop == "Structure/ManifestOnly"

        RULES.fetch(cop, cop)
      end

      def message_of(offense)
        text = offense.message.delete_prefix("#{offense.cop_name}: ")
        return text unless offense.cop_name == "Lint/Syntax"

        PARSE_TEXT.each { |pattern, old| return text.match?(pattern) ? old : text if text.match?(pattern) }
        text
      end

      def manifest_findings(dir, root, manifest_path, _args)
        info = Manifest.check(dir: dir, root: root)
        info["status"] == "ok" ? [] : [["manifest", File.basename(manifest_path), 1, info["detail"]]]
      end

      def write_or_ratchet(args, baseline_path, baseline, counts)
        if args["write-baseline"]
          finish("failed", "#{File.basename(baseline_path)} already exists; use --ratchet to lower it") if File.exist?(baseline_path)
          Baseline.write(baseline_path, counts)
          total = counts.values.sum { |h| h.values.sum }
          finish("ok", "baseline written: #{total} counted across #{counts.length} rules (#{File.basename(baseline_path)})", total: total)
        end
        return unless args["ratchet"]

        fresh, lowered = baseline.ratcheted(counts)
        Baseline.write(baseline_path, fresh)
        finish("ok", "baseline lowered by #{lowered}; counts above the baseline were left as they are", lowered: lowered)
      end

      def report(args, dir, real_root, files, sources, overlay, findings, counts, baseline)
        over = baseline.over(counts)
        lowerable = baseline.lowerable(counts)
        kinds = sources.values.map(&:kind).tally
        @out.puts "design-system-check: #{files.length} stylesheets under #{Pathname.new(real_root).relative_path_from(Pathname.new(dir))} " \
                  "(#{kinds.sort_by { |k, _| k.to_s }.map { |k, c| "#{k} #{c}" }.join(', ')})" \
                  "#{overlay ? "; checking #{overlay.files.length} proposed file#{overlay.files.length == 1 ? '' : 's'}, baseline zero" : ''}"

        over_total = 0
        over.each do |rule, per_file|
          per_file.each do |file, (now, was)|
            over_total += now - was
            @out.puts "#{file}: #{rule} #{now}#{was.positive? ? " (baseline #{was})" : ''}"
            rows = findings.select { |r, f, *| r == rule && f == file }
            rows = rows.first(15) unless args["all"]
            rows.each { |_, _, line, msg| @out.puts "  #{file}:#{line}  #{msg}" }
            @out.puts "  ... #{now - 15} more (use --all)" if !args["all"] && now > 15 && rule != "legacy-rules"
            @out.puts "  #{now} style rules, baseline #{was}: rules were added to a legacy file" if rule == "legacy-rules"
          end
        end
        @out.puts "The baseline can be lowered by #{lowerable}: run bin/design-system-check --ratchet." if lowerable.positive?
        @out.puts "Not checked here: contrast, and whether two mechanisms express one state (read the diff for those)."

        total = counts.values.sum { |h| h.values.sum }
        if over_total.zero?
          finish("ok", "nothing above the baseline (#{total} counted, #{lowerable} lowerable)", counted: total, over: 0)
        else
          places = over.values.sum(&:length)
          finish("failed", "#{over_total} finding#{over_total == 1 ? '' : 's'} above the baseline in #{places} place#{places == 1 ? '' : 's'}", counted: total, over: over_total)
        end
      end
    end
  end
end
