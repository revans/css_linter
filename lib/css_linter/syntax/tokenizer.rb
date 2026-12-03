# frozen_string_literal: true

require "strscan"
require_relative "tokens"

module CSSLinter
  module Syntax
    # CSS Syntax Level 3 tokenizer, working on bytes.
    #
    # Rules that make it robust (NODES.md section 2):
    # - It never raises and every branch consumes at least one byte, so it always terminates.
    # - It does not normalise \r\n or anything else: the token texts rejoin to the input byte for byte (invariant I1).
    # - Every byte >= 0x80 counts as a name character, as the spec says of non-ASCII code points. That makes
    #   invalid UTF-8 harmless here, and keeps this class independent of the string's encoding.
    # - An unclosed comment runs to the end of the file, found with one skip_until, never a retried regex.
    class Tokenizer
      NAME_CHAR = /[A-Za-z0-9_\-\x00\x80-\xFF]/n
      ESCAPE = /\\(?:\h{1,6}(?:\r\n|[ \t\n\r\f])?|[^\n\r\f\h]|\z)/n
      NAME_RUN = /(?:[A-Za-z0-9_\-\x00\x80-\xFF]|\\(?:\h{1,6}(?:\r\n|[ \t\n\r\f])?|[^\n\r\f\h]|\z))*+/n
      WS_RUN = /[ \t\n\r\f]+/n
      # An identifier starts here: ident-start, or `-` then ident-start or `-`, or a valid escape.
      IDENT_AHEAD = /(?:-?(?:[A-Za-z_\x00\x80-\xFF]|\\[^\n\r\f])|--)/n
      IDENT_AT = /\A#{IDENT_AHEAD}/n
      NUMBER_AT = /\A[+-]?(?:\d|\.\d)/n
      NUMBER = /[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?/n
      DQ_STRING = /"(?:[^"\\\n\r\f]|\\(?:\r\n|.|\z))*+/mn
      SQ_STRING = /'(?:[^'\\\n\r\f]|\\(?:\r\n|.|\z))*+/mn
      URL_QUOTED_AHEAD = /\([ \t\n\r\f]*["']/n
      URL_BODY = /\([ \t\n\r\f]*(?:[^ \t\n\r\f"'()\\\x01-\x08\x0b\x0e-\x1f\x7f]|\\(?:\h{1,6}(?:\r\n|[ \t\n\r\f])?|[^\n\r\f\h]|\z))*+[ \t\n\r\f]*(?:\)|\z)/n
      BAD_URL_REST = /\((?:[^)\\]|\\.)*+(?:\)|\z)/mn
      BOM = "\xEF\xBB\xBF".b

      def self.tokenize(text) = new(text).tokenize

      def initialize(text)
        @bytes = text.b
        @s = StringScanner.new(@bytes)
      end

      def tokenize
        kinds = []
        starts = []
        s = @s
        bytes = @bytes
        size = bytes.bytesize
        if bytes.start_with?(BOM)
          kinds << K::WS
          starts << 0
          s.pos = 3
        end
        until s.eos?
          pos = s.pos
          kinds << next_kind(bytes.getbyte(pos), pos)
          starts << pos
        end
        kinds << K::EOF
        starts << size
        Tokens.new(bytes, kinds, starts)
      end

      private

      # Consumes one token starting at pos and returns its kind. Always advances the scanner.
      def next_kind(byte, pos)
        s = @s
        case byte
        when 0x20, 0x09, 0x0A, 0x0D, 0x0C then s.skip(WS_RUN); K::WS
        when 0x2F # /
          if @bytes.getbyte(pos + 1) == 0x2A
            s.pos = pos + 2
            s.skip_until(/\*\//n) || s.terminate
            K::COMMENT
          else
            s.pos = pos + 1; K::DELIM
          end
        when 0x22 then string(DQ_STRING)
        when 0x27 then string(SQ_STRING)
        when 0x23 # #
          if hash_ahead?(pos + 1)
            s.pos = pos + 1; s.skip(NAME_RUN); K::HASH
          else
            s.pos = pos + 1; K::DELIM
          end
        when 0x28 then s.pos = pos + 1; K::LPAREN
        when 0x29 then s.pos = pos + 1; K::RPAREN
        when 0x2C then s.pos = pos + 1; K::COMMA
        when 0x3A then s.pos = pos + 1; K::COLON
        when 0x3B then s.pos = pos + 1; K::SEMICOLON
        when 0x5B then s.pos = pos + 1; K::LBRACKET
        when 0x5D then s.pos = pos + 1; K::RBRACKET
        when 0x7B then s.pos = pos + 1; K::LCURLY
        when 0x7D then s.pos = pos + 1; K::RCURLY
        when 0x2B, 0x2E # + .
          number_ahead?(pos) ? numeric : (s.pos = pos + 1; K::DELIM)
        when 0x2D # -
          if number_ahead?(pos) then numeric
          elsif @bytes.getbyte(pos + 1) == 0x2D && @bytes.getbyte(pos + 2) == 0x3E
            s.pos = pos + 3; K::CDC
          elsif ident_ahead?(pos) then ident_like
          else s.pos = pos + 1; K::DELIM
          end
        when 0x3C # <
          if @bytes.byteslice(pos, 4) == "<!--"
            s.pos = pos + 4; K::CDO
          else
            s.pos = pos + 1; K::DELIM
          end
        when 0x40 # @
          if ident_ahead?(pos + 1)
            s.pos = pos + 1; s.skip(NAME_RUN); K::AT_KEYWORD
          else
            s.pos = pos + 1; K::DELIM
          end
        when 0x5C # \
          ident_ahead?(pos) ? ident_like : (s.pos = pos + 1; K::DELIM)
        when 0x30..0x39 then numeric
        else
          # A-Z a-z _ and every byte >= 0x80 start an identifier; anything else is a single-byte delim.
          if byte == 0x00 || byte == 0x5F || (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) || byte >= 0x80
            ident_like
          else
            s.pos = pos + 1; K::DELIM
          end
        end
      end

      def ident_ahead?(pos) = @bytes.byteslice(pos, 3).match?(IDENT_AT)

      def hash_ahead?(pos)
        b = @bytes.getbyte(pos)
        return false unless b
        return true if b == 0x00 || b == 0x5F || b == 0x2D || (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b >= 0x80
        b == 0x5C && (nb = @bytes.getbyte(pos + 1)) != 0x0A && nb != 0x0D && nb != 0x0C
      end

      def number_ahead?(pos) = @bytes.byteslice(pos, 3).match?(NUMBER_AT)

      def string(re)
        s = @s
        s.skip(re) # the regex consumes the opening quote and the body
        case s.peek(1).getbyte(0)
        when 0x22, 0x27 then s.pos += 1; K::STRING
        when nil then K::STRING          # unclosed at end of file: the spec returns the string
        else K::BAD_STRING                # stopped at a newline: leave the newline for the next token
        end
      end

      def numeric
        s = @s
        s.skip(NUMBER)
        if ident_ahead?(s.pos)
          s.skip(NAME_RUN); K::DIMENSION
        elsif s.peek(1) == "%"
          s.pos += 1; K::PERCENTAGE
        else
          K::NUMBER
        end
      end

      def ident_like
        s = @s
        start = s.pos
        s.skip(NAME_RUN)
        return K::IDENT unless s.peek(1) == "("
        name_end = s.pos
        if name_end - start == 3 && @bytes.byteslice(start, 3).casecmp?("url")
          if s.match?(URL_QUOTED_AHEAD)
            s.pos += 1 # a url( with a quoted argument is an ordinary function token: the `(` belongs to it
            return K::FUNCTION
          end
          return K::URL if s.skip(URL_BODY)
          s.skip(BAD_URL_REST)
          return K::BAD_URL
        end
        s.pos += 1
        K::FUNCTION
      end
    end
  end
end
