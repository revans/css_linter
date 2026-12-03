# frozen_string_literal: true

module CSSLinter
  # One parsed file plus what cops need to know about it: path, kind, tree, buffer, sections.
  class ProcessedSource
    attr_reader :path, :rel, :kind, :result
    # A file somebody proposes (checked against a copy of the real system, reported against zero), not yet part of it.
    def proposed? = @proposed

    def initialize(text, path: "(css)", rel: nil, kind: :component, proposed: false)
      @proposed = proposed
      @path = path
      @rel = rel || path
      @kind = kind
      @result = Syntax.parse(text, path: path)
    end

    def self.from_file(path, rel:, kind:) = new(File.read(path, encoding: "UTF-8", invalid: :replace), path: path, rel: rel, kind: kind)

    def ast = result.ast
    def buffer = result.buffer
    def text = result.text
    def sections = result.sections
    def comments = ast.each_descendant(:comment)
  end
end
