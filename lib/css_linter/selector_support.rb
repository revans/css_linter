# frozen_string_literal: true

module CSSLinter
  # What the selector cops share: which rules they look at, and which class names a rule uses.
  module SelectorSupport
    SKIP_BODIES = %w[font-face property page counter-style].freeze
    KEYFRAMES = /\A(-\w+-)?keyframes\z/

    # A style rule the selector cops look at: not inside @font-face, @property, @page, @counter-style,
    # and not a keyframe step.
    def checkable_rule?(rule)
      return false if rule.each_ancestor(:at_rule).any? { |a| SKIP_BODIES.include?(a.children[0]) }

      !rule.each_ancestor(:at_rule).first&.children&.first.to_s.match?(KEYFRAMES) || rule.parent&.parent&.type != :at_rule
    end

    def in_keyframes?(rule)
      at = rule.parent&.parent
      at&.at_rule_type? && at.children[0].match?(KEYFRAMES)
    end

    def selector_list_of(rule) = rule.children[0]
    def top_level_rule?(rule) = rule.each_ancestor(:rule).none?

    # The class names a rule's resolved selectors contain, each once, as [name, node]. A rule nested in another
    # inherits the parent's classes (the parent's selector is substituted for `&` or prefixed), so those come with
    # node nil. Classes inside :is(), :not(), :where() and :has() count.
    def rule_classes(rule)
      seen = {}
      selector_list_of(rule).each_descendant(:class_selector) { |c| seen[c.children[0]] ||= c }
      rule.each_ancestor(:rule) do |anc|
        selector_list_of(anc).each_descendant(:class_selector) { |c| seen[c.children[0]] ||= nil }
      end
      seen
    end

    def each_class(rule)
      return unless checkable_rule?(rule) && !in_keyframes?(rule)

      rule_classes(rule).each { |name, node| yield name, node || selector_list_of(rule) }
    end
  end
end
