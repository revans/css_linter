# frozen_string_literal: true

require "pathname"

module CSSLinter
  # Finds the stylesheets, parses each, runs the commissioner, feeds a formatter. Exit decision lives in the CLI.
  class Runner
    Result = Struct.new(:files, :offenses, :errors, :kinds, :corrected, keyword_init: true) do
      def offense_count = offenses.values.sum(&:size)
    end

    def initialize(config, paths: [], only: nil, autocorrect: false, formatter: nil)
      @config = config
      @paths = paths
      @only = only
      @autocorrect = autocorrect
      @formatter = formatter
    end

    def files
      root = @config.root
      found =
        if @paths.empty?
          Dir.glob("**/*.css", base: root).reject { |rel| rel.split("/").any? { |p| p.start_with?(".") } }.map { |rel| File.join(root, rel) }
        else
          @paths.flat_map { |p| File.directory?(p) ? Dir.glob("**/*.css", base: p).map { |rel| File.join(p, rel) } : [p] }
        end
      found.map { |f| File.expand_path(f) }.uniq.sort.reject { |abs| @config.file_excluded?(abs) }
    end

    def run
      classes = @only ? Registry.all.select { |k| @only.include?(k.cop_name) } : Registry.all
      list = files
      parsed = parse_all(list)
      commissioner = Commissioner.new(@config, cop_classes: classes, project: project_for(parsed))
      result = Result.new(files: list, offenses: {}, errors: [], kinds: Hash.new(0), corrected: [])
      if @formatter.is_a?(Formatters::Agent)
        @formatter.kinds = result.kinds
        @formatter.errors = result.errors
        @formatter.root = display(@config.root)
      end
      @formatter&.started(list.map { |f| display(f) })
      list.each do |abs|
        source = parsed.fetch(abs)
        rel = source.rel
        kind = source.kind
        shown = display(abs)
        result.kinds[kind] += 1
        @formatter&.file_started(shown, {})
        offenses = commissioner.investigate(source, autocorrect: @autocorrect)
        result.errors.concat(commissioner.errors)
        result.offenses[shown] = offenses
        if @autocorrect && commissioner.corrected_source
          File.write(abs, commissioner.corrected_source)
          result.corrected << shown
        end
        @formatter&.file_finished(shown, offenses)
      end
      @formatter&.finished(list.map { |f| display(f) })
      result
    end

    private

    def rel_of(abs) = Pathname.new(abs).relative_path_from(Pathname.new(@config.root)).to_s

    # Every stylesheet under the root is parsed once (the cross-file facts need all of them), the selected ones are
    # then checked from that same parse. Keys: absolute path.
    def parse_all(selected)
      everything = (Dir.glob("**/*.css", base: @config.root).reject { |r| r.split("/").any? { |p| p.start_with?(".") } }.map { |r| File.join(@config.root, r) } + selected)
                   .map { |f| File.expand_path(f) }.uniq.sort
      everything.to_h do |abs|
        rel = rel_of(abs)
        kind = FileKind.for(rel, @config.legacy + @config.unloaded)
        [abs, ProcessedSource.new(File.read(abs, encoding: "UTF-8", invalid: :replace), path: display(abs), rel: rel, kind: kind)]
      end
    end

    def project_for(parsed)
      index = File.join(@config.root, "components.md")
      Project.new(parsed.values.to_h { |s| [s.rel, s] }, index_text: File.exist?(index) ? File.read(index) : "", unloaded: @config.unloaded)
    end

    # Paths are shown relative to the current directory, which RuboCop's formatters expect.
    def display(abs) = Pathname.new(abs).relative_path_from(Pathname.new(Dir.pwd)).to_s
  end
end
