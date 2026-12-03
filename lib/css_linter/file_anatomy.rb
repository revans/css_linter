# frozen_string_literal: true

module CSSLinter
  # What each kind of file must contain: its section markers, in order, and the word in its header comment.
  # (Ported from the old tool's SECTIONS table and header rule.)
  module FileAnatomy
    SECTIONS = {
      component: %w[tokens component variants states responsive],
      page: %w[tokens layout page responsive],
      layout: %w[tokens layout responsive],
      forms: %w[tokens controls parts states responsive],
      base: %w[document typography focus helpers],
      tokens: %w[color font line space size stack radius border shadow opacity motion breakpoints]
    }.freeze

    HEADER_WORD = { component: "component", forms: "core", base: "core", tokens: "core", layout: "layout", page: "page" }.freeze

    TOKEN_CATEGORY = { "color" => "color", "font" => "font", "line" => "line", "space" => "space", "size" => "size",
                       "stack" => "stack", "radius" => "radius", "border" => "border", "shadow" => "shadow", "opacity" => "opacity",
                       "motion" => "motion", "breakpoint" => "breakpoints" }.freeze

    def self.name_of(rel) = File.basename(rel.to_s, ".css")

    # The top-level nodes that are code (not comments or parse errors), the ones "rule before the first section" counts.
    def self.top_level_items(ast) = ast.children.reject { |n| n.comment_type? || n.error_type? }
  end

  class Cop
    # A zero-length range at the start of the file, for findings about the file as a whole (reported on line 1).
    def file_start = ::Parser::Source::Range.new(processed_source.buffer, 0, 0)
  end
end
