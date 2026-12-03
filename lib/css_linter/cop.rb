# frozen_string_literal: true

module CSSLinter
  # Base class for every cop. A cop defines `on_<node type>(node)` methods (called in source order while the tree is
  # walked once for all cops) and/or `investigate` (called once per file, for file-level rules).
  #
  #   class Important < CSSLinter::Cop
  #     skip_kinds :base
  #     def on_decl(node) = add_offense(node.loc.important, message: "...") if node.important?
  #   end
  class Cop
    class << self
      # File kinds (see FileKind) the cop runs on. Default: every kind.
      def applies_to(*kinds) = (@kinds = kinds.flatten)
      def skip_kinds(*kinds) = (@skipped = kinds.flatten)
      def kinds = @kinds || FileKind::ALL
      def skipped = @skipped || []
      def runs_on?(kind) = kinds.include?(kind) && !skipped.include?(kind)

      # "CSSLinter::Cops::Style::Important" -> "Style/Important"
      def cop_name = @cop_name ||= name.sub(/\ACSSLinter::Cops::/, "").gsub("::", "/")

      def inherited(subclass)
        super
        Registry.register(subclass)
      end

      # The node types this cop wants to see, from its on_<type> methods.
      def callbacks
        @callbacks ||= instance_methods.grep(/\Aon_(?!investigation)/).to_h { |m| [m.to_s.delete_prefix("on_").to_sym, m] }
      end
    end

    attr_reader :config, :processed_source, :offenses, :project

    def initialize(config, processed_source, project: Project.empty)
      @config = config
      @processed_source = processed_source
      @project = project
      @offenses = []
      @corrections = []
      @anchor_lines = {}.compare_by_identity
    end

    # The line an inline directive may also use to switch an offense off: the first line of the thing the offense
    # sits in. A literal on line 4 of a multi-line declaration is reported on line 4, and `disable-next-line` above
    # the declaration (line 1) must still cover it.
    def anchor_line(offense) = @anchor_lines[offense]

    def cop_name = self.class.cop_name
    def cop_config = @cop_config ||= config.for_cop(cop_name)
    def investigate; end

    # Corrections (one Corrector per offense that has a block), applied by the Commissioner when autocorrecting.
    attr_reader :corrections

    # node_or_range: a node, or a Parser::Source::Range (use node.loc.important and the like for a precise range).
    def add_offense(node_or_range, message:, severity: :convention, anchor: nil)
      range = node_or_range.respond_to?(:loc) ? node_or_range.loc.expression : node_or_range
      corrector = nil
      if block_given?
        corrector = RuboCop::Cop::Corrector.new(processed_source.buffer)
        yield corrector
        @corrections << corrector unless corrector.empty?
      end
      # RuboCop's formatters (`simple`, `emacs`) print the message only, so the cop name is part of it, as in RuboCop.
      offense = RuboCop::Cop::Offense.new(severity, range, "#{cop_name}: #{message}", cop_name, corrector ? :correctable : :unsupported, corrector)
      @anchor_lines[offense] = anchor.loc.expression.line if anchor
      @offenses << offense
    end
  end
end
