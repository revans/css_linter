# frozen_string_literal: true

module CSSLinter
  module Syntax
    # Byte offset -> character offset, for files that contain multibyte characters (NODES.md section 2, spike S-C).
    #
    # StringScanner counts bytes; Parser::Source::Range, Corrector and every offense column count characters.
    # A sparse map records only the runs of non-ASCII bytes, so a file with ten multibyte characters costs ten
    # entries, and an ASCII file costs nothing. Built from a BINARY string: on a UTF-8 string, MatchData#begin and
    # String#index convert byte to character by scanning from the start, which made a first version quadratic.
    # Rule: never call a character-offset API on the source string inside a loop.
    class OffsetMap
      def initialize(bytes)
        @bytes = bytes
        @ascii = bytes.ascii_only?
        return if @ascii
        @starts = []
        @ends = []
        @extra = [] # per run: (bytes - chars) accumulated BEFORE the run
        total = 0
        bytes.scan(/[\x80-\xFF]+/n) do
          m = Regexp.last_match
          run = m[0]
          @starts << m.begin(0)
          @ends << m.end(0)
          @extra << total
          total += run.bytesize - run.dup.force_encoding(Encoding::UTF_8).length
        end
      end

      def ascii? = @ascii

      # Character offset for a byte offset that lies on a character boundary (every token start does).
      def char_of(byte_pos)
        return byte_pos if @ascii
        lo = 0
        hi = @starts.size
        while lo < hi
          mid = (lo + hi) / 2
          @starts[mid] <= byte_pos ? lo = mid + 1 : hi = mid
        end
        return byte_pos if lo.zero?
        k = lo - 1
        if byte_pos >= @ends[k]
          byte_pos - extra_through(k)
        else
          chars_in_part = @bytes.byteslice(@starts[k], byte_pos - @starts[k]).force_encoding(Encoding::UTF_8).length
          @starts[k] - @extra[k] + chars_in_part
        end
      end

      private

      def extra_through(k)
        return @extra[k + 1] if k + 1 < @starts.size
        run = @bytes.byteslice(@starts[k], @ends[k] - @starts[k]).force_encoding(Encoding::UTF_8)
        @extra[k] + run.bytesize - run.length
      end
    end
  end
end
