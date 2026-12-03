# frozen_string_literal: true

require "rubocop-ast"

module CSSLinter
  module AST
    # Extra named ranges a node can carry besides its whole-node range (`node.loc.expression`).
    #   decl:   name, colon, important (the `!important` text, or nil)
    #   block:  begin (`{`), end (`}` or nil when the block is unclosed)
    # Parser::Source::Map freezes itself when attached to a node.
    class Location < ::Parser::Source::Map
      attr_reader :name, :colon, :important, :begin, :end

      def initialize(expression, name: nil, colon: nil, important: nil, begin_: nil, end_: nil)
        super(expression)
        @name = name
        @colon = colon
        @important = important
        @begin = begin_
        @end = end_
      end
    end

    # Fixed-arity children, immutable after construction (RuboCop::AST::Node freezes itself), so anything derived
    # later lives on the processed source, never on a node. Shapes: NODES.md section 3.
    class Node < RuboCop::AST::Node
      TYPES = %i[
        stylesheet comment rule at_rule block decl error
        selector_list selector type_selector universal_selector class_selector id_selector attribute_selector
        pseudo_class pseudo_element nesting combinator nth_expr keyframe_selector invalid_part
        value ident number dimension percentage hash_token string url function paren bracket curly delim at_keyword
      ].freeze

      # RuboCop's Node defines <type>_type? only for Ruby types, and NodePattern calls them (spike S-D).
      TYPES.each { |type| define_method(:"#{type}_type?") { self.type == type } }

      def custom_property? = decl_type? && children[0].start_with?("--")
      def important? = decl_type? && children[2] == :important
    end
  end
end
