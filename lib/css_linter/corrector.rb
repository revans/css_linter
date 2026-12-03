# frozen_string_literal: true

require "rubocop-ast" # brings in parser, whose TreeRewriter this builds on

module CSSLinter
  # What a cop's `add_offense { |corrector| ... }` block receives: a TreeRewriter with the settings RuboCop's Corrector
  # uses (two different replacements of one range, or an insertion swallowed by a removal, raise; crossing removals are
  # accepted), taking a node as well as a range. Replaces RuboCop::Cop::Corrector so a run does not load RuboCop.
  class Corrector < ::Parser::Source::TreeRewriter
    NOOP_CONSUMER = ->(_diagnostic) {}

    def initialize(buffer)
      super(buffer, different_replacements: :raise, swallowed_insertions: :raise, crossing_deletions: :accept)
      diagnostics.consumer = NOOP_CONSUMER
    end

    alias rewrite process

    def remove_preceding(node_or_range, size)
      range = to_range(node_or_range)
      remove(range.with(begin_pos: range.begin_pos - size, end_pos: range.begin_pos))
    end

    def remove_leading(node_or_range, size)
      range = to_range(node_or_range)
      remove(range.with(end_pos: range.begin_pos + size))
    end

    def remove_trailing(node_or_range, size)
      range = to_range(node_or_range)
      remove(range.with(begin_pos: range.end_pos - size))
    end

    %i[replace remove insert_before insert_after wrap].each do |name|
      define_method(name) { |target, *rest| super(to_range(target), *rest) }
    end

    private

    def to_range(node_or_range)
      node_or_range.respond_to?(:loc) ? node_or_range.loc.expression : node_or_range
    end
  end
end
