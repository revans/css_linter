# frozen_string_literal: true

module CSSLinter
  module Syntax
    # Token kinds are small Integers (not Symbols) so the two parallel arrays stay unboxed.
    module K
      WS = 0; COMMENT = 1; IDENT = 2; FUNCTION = 3; AT_KEYWORD = 4; HASH = 5; STRING = 6; BAD_STRING = 7
      URL = 8; BAD_URL = 9; DELIM = 10; NUMBER = 11; PERCENTAGE = 12; DIMENSION = 13; COLON = 14; SEMICOLON = 15
      COMMA = 16; LBRACKET = 17; RBRACKET = 18; LPAREN = 19; RPAREN = 20; LCURLY = 21; RCURLY = 22
      CDO = 23; CDC = 24; EOF = 25
      NAMES = %w[WS COMMENT IDENT FUNCTION AT_KEYWORD HASH STRING BAD_STRING URL BAD_URL DELIM NUMBER PERCENTAGE
                 DIMENSION COLON SEMICOLON COMMA LBRACKET RBRACKET LPAREN RPAREN LCURLY RCURLY CDO CDC EOF].freeze
    end

    # The lossless layer: token i spans bytes starts[i]...starts[i + 1]. The last token is EOF (empty).
    # `bytes` is a binary (ASCII-8BIT) copy of the source, so every offset here is a BYTE offset.
    class Tokens
      attr_reader :kinds, :starts, :bytes

      def initialize(bytes, kinds, starts)
        @bytes = bytes
        @kinds = kinds
        @starts = starts
      end

      def size = @kinds.size
      def kind(i) = @kinds[i]
      def start(i) = @starts[i]
      def stop(i) = @starts[i + 1] || @bytes.bytesize

      # The token's text as UTF-8. Only call this when a node needs the text: it allocates.
      def text(i) = @bytes.byteslice(@starts[i], stop(i) - @starts[i]).force_encoding(Encoding::UTF_8)
      def slice(from, to) = @bytes.byteslice(from, to - from).force_encoding(Encoding::UTF_8)

      def name(i) = K::NAMES[@kinds[i]]
    end
  end
end
