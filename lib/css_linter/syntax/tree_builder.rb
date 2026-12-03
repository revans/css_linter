# frozen_string_literal: true

require_relative "tokens"
require_relative "offset_map"
require_relative "../ast/node"

module CSSLinter
  module Syntax
    # Tokens -> tree (NODES.md section 3). Never raises: trouble becomes (error reason) nodes.
    #
    # How matching works: one linear pass over the tokens records, for every opener ( [ { and FUNCTION, the index of
    # its mirror closer, using the spec's rule that inside a block only the block's own closer ends it. After that,
    # "jump over this bracket" is O(1), so nothing in the builder rescans, and a missing `)` swallows the rest the
    # way a browser does. Recursion depth is capped, so 100,000 `{` cannot overflow the stack.
    class TreeBuilder
      MAX_DEPTH = 256

      CLOSER_OF = { K::LPAREN => K::RPAREN, K::FUNCTION => K::RPAREN, K::LBRACKET => K::RBRACKET, K::LCURLY => K::RCURLY }.freeze
      SELECTOR_ARG = %w[is not where has matches -webkit-any -moz-any host host-context slotted cue cue-region global local].freeze
      NTH = %w[nth-child nth-last-child nth-of-type nth-last-of-type nth-col nth-last-col].freeze
      MARKER = /\A\s*@([a-z]+)\s*\z/
      COMBINATORS = { 0x3E => :child, 0x2B => :next, 0x7E => :subsequent }.freeze
      # A hash is an id (a valid selector name) when it starts like an identifier: `-` then a letter, `_`, `-` or an
      # escape, or a letter, `_`, a non-ASCII character or an escape. `#0red` and `#-0red` are "unrestricted".
      ID_START = /\A(?:--|-?(?:[A-Za-z_\x00]|[^\x00-\x7F]|\\[^\n\r\f]))/
      STRING_ESCAPE = /\\(?:(\h{1,6})[ \t\n\r\f]?|\r\n|\n|\r|\f|(.))/m

      Node = AST::Node

      def initialize(tokens, buffer, offsets)
        @t = tokens
        @kinds = tokens.kinds
        @starts = tokens.starts
        @bytes = tokens.bytes
        @size = tokens.bytes.bytesize
        @n = tokens.size
        @buffer = buffer
        @offsets = offsets
        @close = match_brackets
      end

      def build
        items = parse_items(0, @n - 1, true, 0, false)
        make(:stylesheet, items, 0, @size)
      end

      private

      # ---------------------------------------------------------------- plumbing

      def match_brackets
        close = Array.new(@n, -1)
        stack = []
        @kinds.each_with_index do |kind, i|
          case kind
          when K::LPAREN, K::FUNCTION, K::LBRACKET, K::LCURLY
            stack << i
          when K::RPAREN, K::RBRACKET, K::RCURLY
            top = stack.last
            close[stack.pop] = i if top && CLOSER_OF[@kinds[top]] == kind
          end
        end
        close
      end

      def stop_of(i) = i + 1 < @n ? @starts[i + 1] : @size

      def range(b0, b1) = ::Parser::Source::Range.new(@buffer, @offsets.char_of(b0), @offsets.char_of(b1))

      # Most nodes carry only their own range, so they get a plain Map; decl and block get an AST::Location with names.
      def make(type, children, b0, b1)
        Node.new(type, children, location: ::Parser::Source::Map.new(range(b0, b1)))
      end

      def make_named(type, children, b0, b1, **named)
        Node.new(type, children, location: AST::Location.new(range(b0, b1), **named))
      end

      def trivia?(i) = (k = @kinds[i]) == K::WS || k == K::COMMENT

      # Narrow [i, j) so it neither starts nor ends on whitespace or a comment.
      def trim(i, j)
        i += 1 while i < j && trivia?(i)
        j -= 1 while j > i && trivia?(j - 1)
        [i, j]
      end

      def jump(i, limit)
        c = @close[i]
        c < 0 || c >= limit ? limit : c
      end

      # Index of the token that ends the item starting at i: a `;`, a `{` that opens a rule, or a `}` (the parent's
      # closer). Brackets are jumped over. In a custom property (`--x: {...}`) a `{` is part of the value.
      def scan_item(i, limit, custom)
        while i < limit
          case @kinds[i]
          when K::SEMICOLON, K::RCURLY then return i
          when K::LCURLY
            return i unless custom
            i = jump(i, limit)
          when K::LPAREN, K::FUNCTION, K::LBRACKET
            i = jump(i, limit)
          end
          i += 1
        end
        limit
      end

      def custom_declaration?(i)
        return false unless @kinds[i] == K::IDENT && @bytes.getbyte(@starts[i]) == 0x2D && @bytes.getbyte(@starts[i] + 1) == 0x2D
        j = i + 1
        j += 1 while j < @n && trivia?(j)
        @kinds[j] == K::COLON
      end

      # ---------------------------------------------------------------- items

      def parse_items(i, limit, top, depth, keyframes)
        nodes = []
        while i < limit
          case @kinds[i]
          when K::WS, K::SEMICOLON
            i += 1
          when K::COMMENT
            nodes << comment(i)
            i += 1
          when K::CDO, K::CDC
            nodes << make(:error, [:cdo_cdc], @starts[i], stop_of(i))
            i += 1
          when K::RCURLY
            nodes << make(:error, [:unexpected_close], @starts[i], stop_of(i))
            i += 1
          when K::AT_KEYWORD
            node, i = parse_at_rule(i, limit, depth)
            nodes << node
          else
            stop = scan_item(i, limit, custom_declaration?(i))
            if @kinds[stop] == K::LCURLY && stop < limit
              node, i = parse_rule(i, stop, depth, keyframes)
              nodes << node
            elsif top
              first, last = trim(i, stop)
              nodes << make(:error, [:bad_rule], @starts[first], stop_of(last - 1))
              i = last # not `stop`: a comment between the error and the `;` must still be seen
            else
              node, i = parse_declaration(i, stop)
              nodes << node
            end
          end
        end
        nodes
      end

      def comment(i)
        text = @t.text(i)
        unless text.bytesize >= 4 && text.end_with?("*/")
          return make(:error, [:unclosed_comment], @starts[i], stop_of(i))
        end
        body = text[2...-2]
        make(:comment, [body, body[MARKER, 1]], @starts[i], stop_of(i))
      end

      def parse_rule(first, brace, depth, keyframes)
        selectors = parse_selector_list(first, brace, depth + 1, keyframes, @starts[first])
        block, nxt = parse_block(brace, depth, false)
        [make(:rule, [selectors, block], @starts[first], block_end_byte(brace)), nxt]
      end

      def block_end_byte(brace)
        c = @close[brace]
        c < 0 ? @size : stop_of(c)
      end

      # Returns [block node, index after the block]. An unclosed block ends at end of file and ends with an error node.
      def parse_block(open, depth, keyframes)
        close = @close[open]
        eof = @n - 1
        limit = close < 0 ? eof : close
        begin_r = range(@starts[open], stop_of(open))
        if depth >= MAX_DEPTH
          node = make(:error, [:too_deep], @starts[open], block_end_byte(open))
          return [node, close < 0 ? eof : close + 1]
        end
        items = parse_items(open + 1, limit, false, depth + 1, keyframes)
        items << make(:error, [:unclosed_block], @size, @size) if close < 0
        end_r = close < 0 ? nil : range(@starts[close], stop_of(close))
        node = make_named(:block, items, @starts[open], block_end_byte(open), begin_: begin_r, end_: end_r)
        [node, close < 0 ? eof : close + 1]
      end

      def parse_at_rule(i, limit, depth)
        name = @t.text(i)[1..].downcase
        stop = scan_item(i + 1, limit, false)
        prelude = parse_value(i + 1, stop, depth + 1, stop_of(i))
        if @kinds[stop] == K::LCURLY && stop < limit
          block, nxt = parse_block(stop, depth, name.end_with?("keyframes"))
          [make(:at_rule, [name, prelude, block], @starts[i], block_end_byte(stop)), nxt]
        else
          _, last = trim(i + 1, stop)
          finish = last > i + 1 ? stop_of(last - 1) : stop_of(i)
          # Resume right after the last significant token, not at `stop`: a trailing comment must still become a node.
          [make(:at_rule, [name, prelude, nil], @starts[i], finish), last > i + 1 ? last : i + 1]
        end
      end

      # ---------------------------------------------------------------- declarations

      def parse_declaration(i, stop)
        first, last = trim(i, stop)
        finish = last > first ? stop_of(last - 1) : stop_of(first)
        k = first
        colon = nil
        if @kinds[k] == K::IDENT
          j = k + 1
          j += 1 while j < last && trivia?(j)
          colon = j if j < last && @kinds[j] == K::COLON
        end
        return [make(:error, [:bad_declaration], @starts[first], finish), last] unless colon

        name = @t.text(k)
        name = name.downcase unless name.start_with?("--")
        vfrom = colon + 1
        vto = last
        important = nil
        bang_range = nil
        # `!important`: the last two significant tokens are DELIM "!" and IDENT "important".
        _, ve = trim(vfrom, vto)
        if ve - 2 >= vfrom && @kinds[ve - 1] == K::IDENT && @t.text(ve - 1).casecmp?("important")
          b = ve - 2
          b -= 1 while b > vfrom && trivia?(b)
          if @kinds[b] == K::DELIM && @bytes.getbyte(@starts[b]) == 0x21
            important = :important
            bang_range = range(@starts[b], stop_of(ve - 1))
            vto = b
          end
        end
        value = parse_value(vfrom, vto, 1, stop_of(colon))
        node = make_named(:decl, [name, value, important], @starts[first], finish,
                    name: range(@starts[k], stop_of(k)), colon: range(@starts[colon], stop_of(colon)), important: bang_range)
        [node, last]
      end

      # ---------------------------------------------------------------- values

      def parse_value(i, j, depth, anchor)
        i, j = trim(i, j)
        return make(:value, [], anchor, anchor) if i >= j
        items = value_items(i, j, depth)
        make(:value, items, @starts[i], stop_of(j - 1))
      end

      def value_items(i, j, depth)
        items = []
        while i < j
          kind = @kinds[i]
          case kind
          when K::WS, K::COMMENT
            i += 1
          when K::IDENT
            items << make(:ident, [@t.text(i)], @starts[i], stop_of(i)); i += 1
          when K::NUMBER
            items << make(:number, [number_value(@t.text(i))], @starts[i], stop_of(i)); i += 1
          when K::DIMENSION
            text = @t.text(i)
            num = text[/\A[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?/]
            items << make(:dimension, [number_value(num), text[num.length..].downcase], @starts[i], stop_of(i)); i += 1
          when K::PERCENTAGE
            items << make(:percentage, [number_value(@t.text(i).chomp("%"))], @starts[i], stop_of(i)); i += 1
          when K::HASH
            text = @t.text(i)[1..]
            items << make(:hash_token, [text, text.match?(ID_START) ? :id : :unrestricted], @starts[i], stop_of(i)); i += 1
          when K::STRING, K::BAD_STRING
            items << make(:string, [string_value(@t.text(i))], @starts[i], stop_of(i)); i += 1
          when K::URL
            text = @t.text(i)
            body = text[4..]
            body = body.chomp(")") if body.end_with?(")")
            items << make(:url, [unescape(body.gsub(/\A[ \t\n\r\f]+|[ \t\n\r\f]+\z/, ""))], @starts[i], stop_of(i)); i += 1
          when K::BAD_URL
            items << make(:error, [:bad_url], @starts[i], stop_of(i)); i += 1
          when K::FUNCTION
            node, i = bracketed(:function, i, j, depth)
            items << node
          when K::LPAREN
            node, i = bracketed(:paren, i, j, depth)
            items << node
          when K::LBRACKET
            node, i = bracketed(:bracket, i, j, depth)
            items << node
          when K::LCURLY
            node, i = bracketed(:curly, i, j, depth)
            items << node
          when K::AT_KEYWORD
            items << make(:at_keyword, [@t.text(i)[1..].downcase], @starts[i], stop_of(i)); i += 1
          else # COMMA COLON SEMICOLON DELIM and stray closers: one delim each
            items << make(:delim, [@t.text(i)], @starts[i], stop_of(i)); i += 1
          end
        end
        items
      end

      # function / paren / bracket / curly. Returns [node, next index].
      def bracketed(type, i, j, depth)
        c = @close[i]
        closed = c >= 0 && c < j
        inner_end = closed ? c : j
        last_byte = closed ? stop_of(c) : stop_of(j - 1)
        args = if depth >= MAX_DEPTH
                 make(:error, [:too_deep], @starts[i], last_byte)
               else
                 parse_value(i + 1, inner_end, depth + 1, stop_of(i))
               end
        children = type == :function ? [@t.text(i).chomp("(").downcase, args] : [args]
        [make(type, children, @starts[i], last_byte), closed ? c + 1 : j]
      end

      def number_value(text)
        text.match?(/\A[+-]?\d+\z/) ? text.to_i : text.to_f
      end

      def string_value(text)
        quote = text[0]
        inner = text[1..]
        if inner.end_with?(quote) && inner[0...-1][/\\*\z/].length.even?
          inner = inner[0...-1]
        end
        unescape(inner)
      end

      def unescape(str)
        return str unless str.include?("\\")
        str.gsub(STRING_ESCAPE) do
          if (hex = Regexp.last_match(1))
            cp = hex.hex
            cp.zero? || cp > 0x10FFFF || (0xD800..0xDFFF).cover?(cp) ? "�" : [cp].pack("U")
          else
            Regexp.last_match(2).to_s
          end
        end
      end

      # ---------------------------------------------------------------- selectors

      def parse_selector_list(i, j, depth, keyframes, anchor)
        i, j = trim(i, j)
        return make(:selector_list, [], anchor, anchor) if i >= j
        selectors = []
        from = i
        k = i
        while k < j
          case @kinds[k]
          when K::COMMA
            selectors << parse_selector(from, k, depth, keyframes, @starts[k])
            from = k + 1
          when K::LPAREN, K::FUNCTION, K::LBRACKET
            k = jump(k, j)
          end
          k += 1
        end
        selectors << parse_selector(from, j, depth, keyframes, stop_of(j - 1))
        make(:selector_list, selectors, @starts[i], stop_of(j - 1))
      end

      def parse_selector(a, b, depth, keyframes, anchor)
        a, b = trim(a, b)
        return make(:selector, [], anchor, anchor) if a >= b
        parts = []
        pending_ws = nil
        after_combinator = true
        k = a
        add = lambda do |node|
          if pending_ws && !after_combinator && !parts.empty?
            parts << make(:combinator, [:descendant], pending_ws[0], pending_ws[1])
          end
          pending_ws = nil
          after_combinator = false
          parts << node
        end
        while k < b
          kind = @kinds[k]
          case kind
          when K::WS
            pending_ws = pending_ws ? [pending_ws[0], stop_of(k)] : [@starts[k], stop_of(k)]
            k += 1
          when K::COMMENT
            k += 1
          when K::IDENT
            add.call(make(:type_selector, [@t.text(k).downcase], @starts[k], stop_of(k))); k += 1
          when K::HASH
            text = @t.text(k)[1..]
            add.call(make(text.match?(ID_START) ? :id_selector : :invalid_part, [text], @starts[k], stop_of(k))); k += 1
          when K::PERCENTAGE
            node = keyframes ? make(:keyframe_selector, [@t.text(k)], @starts[k], stop_of(k)) : make(:invalid_part, [@t.text(k)], @starts[k], stop_of(k))
            add.call(node); k += 1
          when K::LBRACKET
            node, k = attribute_selector(k, b)
            add.call(node)
          when K::COLON
            node, k = pseudo(k, b, depth)
            add.call(node)
          when K::DELIM
            ch = @bytes.getbyte(@starts[k])
            if (kind_sym = COMBINATORS[ch])
              parts << make(:combinator, [kind_sym], @starts[k], stop_of(k))
              pending_ws = nil
              after_combinator = true
              k += 1
            elsif ch == 0x7C && k + 1 < b && @kinds[k + 1] == K::DELIM && @bytes.getbyte(@starts[k + 1]) == 0x7C
              parts << make(:combinator, [:column], @starts[k], stop_of(k + 1))
              pending_ws = nil
              after_combinator = true
              k += 2
            elsif ch == 0x2A
              add.call(make(:universal_selector, [], @starts[k], stop_of(k))); k += 1
            elsif ch == 0x26
              add.call(make(:nesting, [], @starts[k], stop_of(k))); k += 1
            elsif ch == 0x2E && k + 1 < b && @kinds[k + 1] == K::IDENT
              add.call(make(:class_selector, [@t.text(k + 1)], @starts[k], stop_of(k + 1))); k += 2
            else
              add.call(make(:invalid_part, [@t.text(k)], @starts[k], stop_of(k))); k += 1
            end
          else
            # Anything else cannot be part of a selector. A bracketed thing is consumed whole so progress is certain.
            last = kind == K::FUNCTION || kind == K::LPAREN ? [jump(k, b), b - 1].min : k
            add.call(make(:invalid_part, [@t.slice(@starts[k], stop_of(last))], @starts[k], stop_of(last)))
            k = last + 1
          end
        end
        make(:selector, parts, @starts[a], stop_of(b - 1))
      end

      def pseudo(k, b, depth)
        double = k + 1 < b && @kinds[k + 1] == K::COLON
        n = double ? k + 2 : k + 1
        type = double ? :pseudo_element : :pseudo_class
        if n < b && @kinds[n] == K::IDENT
          [make(type, [@t.text(n).downcase, nil], @starts[k], stop_of(n)), n + 1]
        elsif n < b && @kinds[n] == K::FUNCTION
          name = @t.text(n).chomp("(").downcase
          c = @close[n]
          closed = c >= 0 && c < b
          inner_end = closed ? c : b
          last = closed ? c : b - 1
          arg =
            if depth >= MAX_DEPTH
              make(:error, [:too_deep], @starts[n], stop_of(last))
            elsif SELECTOR_ARG.include?(name)
              parse_selector_list(n + 1, inner_end, depth + 1, false, stop_of(n))
            elsif NTH.include?(name)
              first, fin = trim(n + 1, inner_end)
              text = first < fin ? @t.slice(@starts[first], stop_of(fin - 1)) : ""
              make(:nth_expr, [text], first < fin ? @starts[first] : stop_of(n), first < fin ? stop_of(fin - 1) : stop_of(n))
            else
              parse_value(n + 1, inner_end, depth + 1, stop_of(n))
            end
          [make(type, [name, arg], @starts[k], stop_of(last)), last + 1]
        else
          [make(:invalid_part, [@t.slice(@starts[k], stop_of(n - 1))], @starts[k], stop_of(n - 1)), n]
        end
      end

      def attribute_selector(k, b)
        c = @close[k]
        unless c >= 0 && c < b
          return [make(:invalid_part, [@t.slice(@starts[k], stop_of(b - 1))], @starts[k], stop_of(b - 1)), b]
        end
        sig = ((k + 1)...c).reject { |x| trivia?(x) }
        node = parse_attribute(sig, k, c)
        node ||= make(:invalid_part, [@t.slice(@starts[k], stop_of(c))], @starts[k], stop_of(c))
        [node, c + 1]
      end

      def parse_attribute(sig, k, c)
        return nil if sig.empty? || @kinds[sig[0]] != K::IDENT
        name = @t.text(sig[0]).downcase
        value = op = modifier = nil
        idx = 1
        if (tok = sig[idx])
          return nil unless @kinds[tok] == K::DELIM
          ch = @bytes.getbyte(@starts[tok])
          if ch == 0x3D
            op = "="
            idx += 1
          elsif "~|^$*".bytes.include?(ch) && (eq = sig[idx + 1]) && @kinds[eq] == K::DELIM && @bytes.getbyte(@starts[eq]) == 0x3D
            op = "#{ch.chr}="
            idx += 2
          else
            return nil
          end
          vt = sig[idx] or return nil
          case @kinds[vt]
          when K::IDENT then value = @t.text(vt)
          when K::STRING then value = string_value(@t.text(vt))
          else return nil
          end
          idx += 1
          if (mt = sig[idx])
            return nil unless @kinds[mt] == K::IDENT && %w[i s].include?(@t.text(mt).downcase)
            modifier = @t.text(mt).downcase
            idx += 1
          end
          return nil if sig[idx]
        end
        make(:attribute_selector, [name, op, value, modifier], @starts[k], stop_of(c))
      end
    end
  end
end
