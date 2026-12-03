# frozen_string_literal: true

module CSSLinter
  # Inline switches, written as comments:
  #
  #   /* css_linter:disable Tokens/PlainValue -- the brand colour is fixed by the logo */
  #   ... lines ...
  #   /* css_linter:enable Tokens/PlainValue */
  #   /* css_linter:disable-next-line Style/Important -- vendor widget needs it */
  #
  # House rule: never switch a cop off to make a run pass. So a reason after ` -- ` is REQUIRED. A `disable` without
  # one does nothing and is itself reported (Lint/DirectiveReason), and that report cannot be switched off.
  # `all` may stand for every cop.
  class Directives
    PATTERN = /\A\s*css_linter:(?<action>disable-next-line|disable|enable)\s+(?<cops>[A-Za-z][A-Za-z\/ ,]*?)(?:\s+--\s+(?<reason>\S.*?))?\s*\z/m
    REASON_COP = "Lint/DirectiveReason"

    attr_reader :problems # offenses for directives that are malformed or have no reason

    def initialize(processed_source)
      @spans = Hash.new { |h, k| h[k] = [] } # cop name or "all" => [[first_line, last_line], ...]
      @problems = []
      open = {}
      processed_source.comments.each do |c|
        m = PATTERN.match(c.children[0]) or next
        range = c.loc.expression
        cops = m[:cops].split(/[,\s]+/).reject(&:empty?)
        # Only switching a cop OFF needs a reason; switching it back on is always safe.
        if m[:reason].nil? && m[:action] != "enable"
          @problems << RuboCop::Cop::Offense.new(:convention, range, "#{REASON_COP}: `css_linter:#{m[:action]}` needs a reason: add ` -- why` before the closing `*/`. Without one it does nothing.", REASON_COP, :unsupported)
          next
        end
        line = range.last_line
        case m[:action]
        when "disable-next-line" then cops.each { |n| @spans[n] << [line + 1, line + 1] }
        when "disable" then cops.each { |n| open[n] ||= line }
        when "enable" then cops.each { |n| (first = open.delete(n)) && @spans[n] << [first, line] }
        end
      end
      open.each { |n, first| @spans[n] << [first, Float::INFINITY] }
    end

    def disabled?(cop_name, line)
      [cop_name, "all"].any? { |n| @spans.key?(n) && @spans[n].any? { |a, b| line >= a && line <= b } }
    end
  end
end
