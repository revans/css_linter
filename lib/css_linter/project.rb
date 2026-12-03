# frozen_string_literal: true

module CSSLinter
  # Facts that need more than one file: which blocks the component files own, which custom properties are declared
  # anywhere, what the components index lists. Built once per run from every stylesheet under the root, whether or
  # not the run was narrowed to some of them. Everything is computed on first use.
  class Project
    INDEX_LINE = /\A\s*(?:[-*]\s+)?`?([a-z][a-z0-9-]*)`?\s*:/

    attr_reader :sources, :index_text, :unloaded

    # sources: { rel path => ProcessedSource }. index_text: the text of components.md ("" when there is none).
    def initialize(sources = {}, index_text: "", unloaded: [])
      @sources = sources
      @index_text = index_text
      @unloaded = unloaded
    end

    def self.empty = new

    # The block each component file owns: its file name without ".css".
    def component_blocks = @component_blocks ||= sources.select { |_, s| s.kind == :component }.keys.map { |rel| FileAnatomy.name_of(rel) }.to_set

    # Custom property name => true, for every one declared in any file at all (inside @font-face and the like too).
    def declared_anywhere = (@facts ||= scan_declarations)[0]

    # The ones a component or forms.css declares: the only ones a page or layout may set.
    def component_declared = (@facts ||= scan_declarations)[1]

    def index_blocks = @index_blocks ||= index_text.lines.filter_map { |l| l[INDEX_LINE, 1] }.to_set

    def unloaded?(rel) = unloaded.any? { |g| File.fnmatch?(g, rel, FileKind::GLOB) }

    private

    def scan_declarations
      all = {}
      by_component = {}
      sources.each do |rel, source|
        source.ast.each_descendant(:decl) do |d|
          prop = d.children[0]
          next unless prop.start_with?("--")

          all[prop] = true
          by_component[prop] = rel if %i[component forms].include?(source.kind)
        end
      end
      [all, by_component]
    end
  end
end
