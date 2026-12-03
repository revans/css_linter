# frozen_string_literal: true

require_relative "../test_helper"
require "json"

# Tokenizer conformance against the css-parsing-tests component_value_list cases (CC0, vendored in
# test/fixtures/css-parsing-tests). The suite expects component values, so tokens are folded into nested
# blocks here with the same bracket rule the tree builder uses.
class ConformanceTest < Minitest::Test
  K = CSSLinter::Syntax::K
  NUMBER = /\A[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?/
  UNESCAPE = /\\(?:(\h{1,6})(?:\r\n|[ \t\n\r\f])?|(.))/m

  def unescape(s)
    s = s.tr("\u0000", "\uFFFD")
    s = s.sub(/(?<!\\)((?:\\\\)*)\\\z/) { "#{$1}\uFFFD" } # an unpaired backslash at the very end is an escape of EOF
    s.gsub(UNESCAPE) do
      if (hex = Regexp.last_match(1))
        cp = hex.hex
        cp.zero? || cp > 0x10FFFF || (0xD800..0xDFFF).cover?(cp) ? "\uFFFD" : [cp].pack("U")
      else
        Regexp.last_match(2)
      end
    end
  end

  def numeric(text)
    num = text[NUMBER]
    value = num.match?(/\A[+-]?\d+\z/) ? num.to_i : num.to_f
    [num, value, num.match?(/\A[+-]?\d+\z/) ? "integer" : "number", text[num.length..]]
  end

  def string_value(text)
    q = text[0]
    inner = text[1..]
    inner = inner[0...-1] if inner.end_with?(q) && inner[0...-1][/\\*\z/].length.even?
    inner = inner.sub(/(?<!\\)((?:\\\\)*)\\\z/, '\1') # an unpaired backslash at EOF inside a string is dropped
    unescape(inner.gsub(/\\\r?\n/, ""))
  end

  OPEN = { K::FUNCTION => ["function", K::RPAREN], K::LPAREN => ["()", K::RPAREN], K::LBRACKET => ["[]", K::RBRACKET], K::LCURLY => ["{}", K::RCURLY] }.freeze

  def component_values(css)
    t = CSSLinter::Syntax::Tokenizer.tokenize(css)
    frames = [[[], nil]]
    emit = ->(v) { frames.last[0] << v }
    t.size.times do |i|
      text = t.text(i)
      case t.kind(i)
      when K::EOF, K::COMMENT then next
      when K::WS then emit.(" ")
      when K::IDENT then emit.(["ident", unescape(text)])
      when K::STRING then emit.(["string", string_value(text)])
      when K::BAD_STRING then emit.(["error", "bad-string"])
      when K::BAD_URL then emit.(["error", "bad-url"])
      when K::URL then emit.(["url", unescape(text[4..].chomp(")").gsub(/\A[ \t\n\r\f]+|[ \t\n\r\f]+\z/, ""))])
      when K::NUMBER then n = numeric(text); emit.(["number", n[0], n[1], n[2]])
      when K::PERCENTAGE then n = numeric(text.chomp("%")); emit.(["percentage", n[0], n[1], n[2]])
      when K::DIMENSION then n = numeric(text); emit.(["dimension", n[0], n[1], n[2], unescape(n[3])])
      when K::HASH then body = text[1..]; emit.(["hash", unescape(body),  body.match?(CSSLinter::Syntax::TreeBuilder::ID_START) ? "id" : "unrestricted"])
      when K::AT_KEYWORD then emit.(["at-keyword", unescape(text[1..])])
      when K::FUNCTION, K::LPAREN, K::LBRACKET, K::LCURLY
        label, closer = OPEN[t.kind(i)]
        frames << [label == "function" ? [label, unescape(text.chomp("("))] : [label], closer]
      when K::RPAREN, K::RBRACKET, K::RCURLY
        if frames.size > 1 && frames.last[1] == t.kind(i)
          done = frames.pop[0]
          emit.(done)
        else
          emit.(["error", text]) # this older suite spells a stray closer as an error; the current spec calls it a delim
        end
      else emit.(text) # delims, colon, semicolon, comma, CDO, CDC
      end
    end
    emit.(frames.pop[0]) while frames.size > 1
    frames[0][0]
  end

  cases = JSON.parse(File.read(File.expand_path("../fixtures/css-parsing-tests/component_value_list.json", __dir__))).each_slice(2).to_a

  def strip_eof_errors(x)
    case x
    when Array
      return nil if x[0] == "error" && x[1].to_s.start_with?("eof-")
      x.map { |e| strip_eof_errors(e) }.compact
    else x
    end
  end

  cases.each_with_index do |(input, expected), n|
    define_method(:"test_case_#{format('%02d', n)}_#{input.inspect[0, 30].gsub(/\W+/, '_')}") do
      skip "unicode-range was removed from the spec" if expected.to_s.include?("unicode-range")
      skip "include-match tokens (~= |= ^= $= *=) were removed from the spec; they are delims now" if expected.include?("~=") || expected.flatten.include?("^=")
      assert_equal strip_eof_errors(expected), strip_eof_errors(component_values(input)), "input: #{input.inspect}"
    end
  end
end
