# frozen_string_literal: true

require_relative "node"

module CSSLinter
  module AST
    # Which `/* @section */` a position falls in. Built once from the comment nodes that carry a marker, and held
    # outside the (frozen) tree, as NODES.md section 5 says. Same rule as the prototype's `section_at`: a position
    # belongs to the last marker that begins at or before it; before the first marker there is no section.
    class SectionMap
      Marker = Struct.new(:name, :begin_pos, :line, :depth, keyword_init: true)

      attr_reader :markers

      def initialize(ast)
        @markers = []
        collect(ast, 0)
        @offsets = @markers.map(&:begin_pos)
      end

      def section_at(char_pos)
        idx = @offsets.bsearch_index { |o| o > char_pos } || @offsets.size
        idx.zero? ? nil : @markers[idx - 1].name
      end

      def section_of(node) = section_at(node.loc.expression.begin_pos)

      def names = @markers.map(&:name)

      private

      def collect(node, depth)
        node.each_child_node do |child|
          if child.comment_type?
            name = child.children[1]
            r = child.loc.expression
            @markers << Marker.new(name: name, begin_pos: r.begin_pos, line: r.line, depth: depth) if name
          elsif child.block_type?
            collect(child, depth + 1)
          else
            collect(child, depth)
          end
        end
      end
    end
  end
end
