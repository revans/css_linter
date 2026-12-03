# frozen_string_literal: true

require "pathname"

module CSSLinter
  # Finds the stylesheets, parses each, runs the commissioner, counts, compares with the baseline and feeds a formatter.
  # The exit decision lives in the CLI.
  #
  # Counts are per cop and per file (file: path under the root). A run fails only where a count is above the baseline;
  # a place with no entry has a baseline of zero. `Structure/LegacyRuleCount` is not a cop but a count: the style rules
  # in each legacy file, so rules added to a legacy file fail.
  class Runner
    LEGACY_RULES = "Structure/LegacyRuleCount"

    Result = Struct.new(:files, :offenses, :errors, :kinds, :corrected, :counts, :over, :lowerable, :message, keyword_init: true) do
      def offense_count = offenses.values.sum(&:size)
      def over_total = over.sum { |_, per_file| per_file.sum { |_, (now, was)| now - was } }
      def counted = counts.sum { |_, per_file| per_file.values.sum }
      def failed? = !over_total.zero? || !errors.empty?
    end

    # baseline_path: where the baseline lives. write_baseline / ratchet: record or lower it instead of reporting.
    # overlay_dir: a folder of proposed files, checked against the real system and reported against zero.
    def initialize(config, paths: [], only: nil, autocorrect: false, formatter: nil, baseline_path: nil, write_baseline: false, ratchet: false, overlay_dir: nil)
      @config = config
      @paths = paths
      @only = only
      @autocorrect = autocorrect
      @formatter = formatter
      @baseline_path = baseline_path
      @write_baseline = write_baseline
      @ratchet = ratchet
      @overlay_dir = overlay_dir
      @cleanup = []
      @root = config.root
    end

    def files
      found =
        if @overlay
          @overlay.files.map { |rel| File.join(@root, rel) }
        elsif @paths.empty?
          stylesheets_under(@root)
        else
          @paths.flat_map { |p| File.directory?(p) ? stylesheets_under(p) : [p] }
        end
      found.map { |f| File.expand_path(f) }.uniq.sort.reject { |abs| @config.file_excluded?(abs) }
    end

    def run
      check_flags!
      if @overlay_dir
        @overlay = Overlay.build(@root, File.expand_path(@overlay_dir), cleanup: @cleanup)
        @root = @overlay.work
      end
      classes = @only ? Registry.all.select { |k| @only.include?(k.cop_name) } : Registry.all
      list = files
      parsed = parse_all(list)
      proposed = @overlay&.proposed_tokens_source
      parsed[File.join(@root, Overlay::PROPOSED_TOKENS)] = proposed if proposed
      list = list + [File.join(@root, Overlay::PROPOSED_TOKENS)] if proposed
      commissioner = Commissioner.new(@config, cop_classes: classes, project: project_for(parsed))
      result = Result.new(files: list, offenses: {}, errors: [], kinds: Hash.new(0), corrected: [], counts: {})

      by_rel = {}
      list.each do |abs|
        source = parsed.fetch(abs)
        shown = display(abs, source)
        result.kinds[source.kind] += 1
        offenses = commissioner.investigate(source, autocorrect: @autocorrect)
        result.errors.concat(commissioner.errors)
        result.offenses[shown] = offenses
        by_rel[shown] = source.rel
        if @autocorrect && commissioner.corrected_source
          File.write(abs, commissioner.corrected_source)
          result.corrected << shown
        end
      end

      result.counts = count(result.offenses, by_rel, list.map { |abs| parsed.fetch(abs) })
      baseline = @overlay ? Baseline.new : Baseline.read(baseline_file)
      return record(baseline, result) if @write_baseline || @ratchet

      result.over = baseline.over(result.counts)
      result.lowerable = baseline.lowerable(result.counts)
      report(result, by_rel, parsed, baseline)
      result
    ensure
      @cleanup.each { |d| FileUtils.remove_entry(d) if File.exist?(d) }
    end

    private

    def stylesheets_under(dir) = Dir.glob("**/*.css", base: dir).reject { |rel| rel.split("/").any? { |p| p.start_with?(".") } }.map { |rel| File.join(dir, rel) }

    def baseline_file = @baseline_path || File.join(@config.dir, ".css_linter_baseline.json")

    def check_flags!
      return unless @write_baseline || @ratchet || @overlay_dir

      raise ConfigError, "--write-baseline and --ratchet cannot be used together" if @write_baseline && @ratchet
      raise ConfigError, "--overlay cannot be combined with --write-baseline or --ratchet" if @overlay_dir && (@write_baseline || @ratchet)
      return if @overlay_dir

      what = @write_baseline ? "--write-baseline" : "--ratchet"
      raise ConfigError, "#{what} needs a whole run: leave out the paths and --only (the counts of files it skipped would be lost)" if @only || !@paths.empty?
    end

    # { cop => { file under the root => n } }
    def count(offenses, by_rel, sources)
      counts = Hash.new { |h, k| h[k] = Hash.new(0) }
      offenses.each { |shown, list| list.each { |o| counts[o.cop_name][by_rel.fetch(shown)] += 1 } }
      unless @only
        sources.select { |s| s.kind == :legacy }.each do |s|
          n = s.ast.each_descendant(:rule).count
          counts[LEGACY_RULES][s.rel] = n if n.positive?
        end
      end
      counts.sort.to_h { |cop, per_file| [cop, per_file.sort.to_h] }
    end

    def record(baseline, result)
      if @write_baseline
        raise ConfigError, "#{File.basename(baseline_file)} already exists; use --ratchet to lower it" if File.exist?(baseline_file)

        Baseline.write(baseline_file, result.counts)
        result.over = {}
        result.lowerable = 0
        result.message = "baseline written: #{result.counted} counted across #{result.counts.length} rules (#{File.basename(baseline_file)})"
      else
        fresh, lowered = baseline.ratcheted(result.counts)
        Baseline.write(baseline_file, fresh)
        result.over = {}
        result.lowerable = 0
        result.message = "baseline lowered by #{lowered}; counts above the baseline were left as they are"
      end
      result
    end

    # Only the places above the baseline are reported, whatever the format.
    def report(result, by_rel, parsed, baseline)
      kept = result.offenses.to_h { |shown, offs| [shown, offs.select { |o| result.over.dig(o.cop_name, by_rel[shown]) }] }
      if @formatter.is_a?(Formatters::Agent)
        @formatter.kinds = result.kinds
        @formatter.errors = result.errors
        @formatter.root = @overlay ? nil : display(@config.root, nil)
        @formatter.summary = Formatters::Agent::Summary.new(result: result, by_rel: by_rel, overlay_files: @overlay&.files&.size, baseline_name: File.basename(baseline_file))
      end
      shown_list = result.offenses.keys
      @formatter&.started(shown_list)
      kept.each do |shown, offs|
        @formatter&.file_started(shown, {})
        @formatter&.file_finished(shown, @formatter.is_a?(Formatters::Agent) ? offs : offs.map(&:to_rubocop))
      end
      @formatter&.finished(shown_list)
    end

    # Every stylesheet under the root is parsed once (the cross-file facts need all of them); the selected ones are
    # then checked from that same parse. Keys: absolute path.
    def parse_all(selected)
      everything = (stylesheets_under(@root) + selected).map { |f| File.expand_path(f) }.uniq.sort
      everything.to_h do |abs|
        rel = Pathname.new(abs).relative_path_from(Pathname.new(@root)).to_s
        kind = FileKind.for(rel, @config.legacy + @config.unloaded)
        [abs, ProcessedSource.new(File.read(abs, encoding: "UTF-8", invalid: :replace), path: display(abs, nil), rel: rel, kind: kind)]
      end
    end

    def project_for(parsed)
      index = File.join(@root, "components.md")
      text = (File.exist?(index) ? File.read(index) : "") + (@overlay ? "\n#{@overlay.index_text}" : "")
      Project.new(parsed.values.to_h { |s| [s.rel, s] }, index_text: text, unloaded: @config.unloaded)
    end

    # Paths are shown relative to the current directory, which RuboCop's formatters expect; in an overlay, relative to
    # the design system root (the temporary copy has no meaningful path).
    def display(abs, source)
      return source.rel if @overlay && source
      return Pathname.new(abs).relative_path_from(Pathname.new(@root)).to_s if @overlay

      Pathname.new(abs).relative_path_from(Pathname.new(Dir.pwd)).to_s
    end
  end
end
