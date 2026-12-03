# frozen_string_literal: true

module CSSLinter
  # Runs the enabled cops over one file: one walk of the tree for all cops, in source order.
  # A cop that raises does not stop the run: the failure is recorded in `errors` and the other cops carry on
  # (RuboCop does the same).
  class Commissioner
    InternalError = Struct.new(:cop_name, :path, :error, keyword_init: true)

    attr_reader :offenses, :errors, :corrected_source

    def initialize(config, cop_classes: Registry.all, project: Project.empty)
      @project = project
      @config = config
      @cop_classes = cop_classes
    end

    # Returns the offenses (sorted by position), with disabled ones removed.
    def investigate(processed_source, autocorrect: false)
      @errors = []
      cops = @cop_classes
             .select { |k| @config.enabled?(k.cop_name) && k.runs_on?(processed_source.kind) && @config.cop_includes_file?(k.cop_name, File.expand_path(processed_source.path)) }
             .map { |k| k.new(@config, processed_source, project: @project) }
      guard(cops, nil, processed_source) { |cop| cop.investigate }
      dispatch(cops, processed_source)

      directives = Directives.new(processed_source)
      found = cops.flat_map { |cop| cop.offenses.map { |o| [o, cop] } }.reject { |o, cop| switched_off?(directives, o, cop) }.map(&:first)
      @offenses = (found + directives.problems).sort_by { |o| [o.location.begin_pos, o.cop_name] }
      @corrected_source = autocorrect ? apply_corrections(cops, processed_source, directives) : nil
      @offenses
    end

    private

    def switched_off?(directives, offense, cop)
      return true if directives.disabled?(offense.cop_name, offense.line)

      (anchor = cop.anchor_line(offense)) ? directives.disabled?(offense.cop_name, anchor) : false
    end

    def dispatch(cops, processed_source)
      table = Hash.new { |h, k| h[k] = [] }
      cops.each { |cop| cop.class.callbacks.each { |type, meth| table[type] << [cop, meth] } }
      return if table.empty?
      stack = [processed_source.ast]
      until stack.empty?
        node = stack.pop
        table.fetch(node.type, nil)&.each { |cop, meth| guard([cop], node, processed_source) { |c| c.public_send(meth, node) } }
        children = node.each_child_node.to_a
        stack.concat(children.reverse) # preorder, in source order; iterative so deep trees cannot overflow the stack
      end
    end

    def guard(cops, node, processed_source)
      cops.each do |cop|
        yield cop
      rescue StandardError => e
        @errors << InternalError.new(cop_name: cop.cop_name, path: processed_source.path, error: e)
      end
    end

    # One pass: merge every correction that does not collide with one already accepted. Run again for the rest.
    def apply_corrections(cops, processed_source, directives)
      corrector = RuboCop::Cop::Corrector.new(processed_source.buffer)
      cops.each do |cop|
        cop.corrections.each do |c|
          next if cop.offenses.any? { |o| o.corrector.equal?(c) && switched_off?(directives, o, cop) }
          begin
            corrector.merge!(c)
          rescue ::Parser::ClobberingError
            next
          end
        end
      end
      corrector.empty? ? nil : corrector.rewrite
    end
  end
end
