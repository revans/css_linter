# frozen_string_literal: true

require "rubocop-ast"

module CSSLinter
  module Syntax
    # Parser::Source::Buffer rewrites "\r\n" to "\n" when it takes a source (`raw_source=` runs gsub). Our offsets come
    # from the original bytes, so on a CRLF file every range after the first line would drift by one character per
    # line, and a corrector would write back LF. This buffer keeps the text exactly as read.
    #
    # It sets the two instance variables the parent's `raw_source=` sets. test/syntax/buffer_test.rb fails loudly if a
    # `parser` upgrade changes that, rather than letting ranges quietly point at the wrong text.
    #
    # It also replaces `line_begins`. The parent finds each newline with `String#index(\"\\n\", from)`, and on a
    # string with any multibyte character that call converts the character offset to bytes by scanning from the start:
    # quadratic. Measured here: the first `loc.line` on a 1 MB stylesheet with one "→" took 25 s. The version below is
    # one linear pass and returns exactly what the parent returns (checked in buffer_test.rb).
    class Buffer < ::Parser::Source::Buffer
      def raw_source=(input)
        raise ArgumentError, "Source::Buffer is immutable" if @source

        @source = input.dup.freeze
        # Same as the parent: a UTF-32 copy makes Buffer#slice by character index O(1) on non-ASCII text.
        @slice_source = @source.encode(Encoding::UTF_32LE) if !@source.ascii_only? && @source.encoding != Encoding::UTF_32LE && @source.encoding != Encoding::BINARY
      end

      private

      # [0, the character offset just after each "\n", source.size + 1]
      def line_begins
        @line_begins ||= begin
          begins = [0]
          pos = 0
          @source.each_line do |line|
            pos += line.length
            begins << pos if line.end_with?("\n")
          end
          begins << @source.size + 1
          begins
        end
      end
    end
  end
end
