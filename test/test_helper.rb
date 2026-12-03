# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "minitest/autorun"
require "rubocop"
require "css_linter"

module SyntaxHelper
  # Whitespace-collapsed s-expression of the tree (NODES.md section 3 is checked against this).
  def sexp(css)
    CSSLinter::Syntax.parse(css).ast.to_sexp.gsub(/\s+/, " ").gsub("( ", "(").gsub(/ \)/, ")")
  end

  def parse(css) = CSSLinter::Syntax.parse(css)

  def node_of(css, type) = parse(css).ast.each_descendant(type).first
end

module TreeInvariants
  GAP = %r{\A(?:\s|;|/\*.*?\*/)*\z}m

  # I1: token texts rejoin to the source, byte for byte; offsets strictly increase.
  def assert_lossless(result)
    t = result.tokens
    joined = String.new(encoding: Encoding::BINARY)
    (0...t.size).each { |i| joined << t.bytes.byteslice(t.start(i), t.stop(i) - t.start(i)) }
    assert_equal result.text.b, joined, "I1: tokens do not rejoin to the source"
    (1...t.size).each { |i| assert_operator t.start(i), :>, t.start(i - 1), "token #{i} did not advance" }
    assert_equal result.text.bytesize, t.start(t.size - 1), "EOF token is not at the end"
  end

  # Every node lies inside its parent; siblings are ordered and do not overlap; ranges are inside the file.
  def assert_sound(result)
    len = result.text.length
    check = lambda do |node, parent|
      r = node.loc.expression
      assert_operator r.begin_pos, :<=, r.end_pos, "#{node.type} range is backwards"
      assert_operator r.end_pos, :<=, len, "#{node.type} range is past the end of the file"
      if parent
        pr = parent.loc.expression
        assert r.begin_pos >= pr.begin_pos && r.end_pos <= pr.end_pos, "#{node.type} #{r.begin_pos}...#{r.end_pos} outside #{parent.type} #{pr.begin_pos}...#{pr.end_pos}"
      end
      prev = nil
      node.each_child_node do |c|
        cr = c.loc.expression
        assert_operator cr.begin_pos, :>=, prev, "#{c.type} overlaps its previous sibling in #{node.type}" if prev
        prev = cr.end_pos
        check.call(c, node)
      end
    end
    check.call(result.ast, nil)
  end

  # I2: between the children of a stylesheet or a block there is only whitespace, comments and `;`
  # (and the block's own braces); between a rule's selector list and its block, only whitespace and comments.
  def assert_covered(result)
    src = result.buffer.source
    result.ast.each_node(:stylesheet, :block) do |node|
      r = node.loc.expression
      from = r.begin_pos
      from += 1 if node.block_type? # the `{`
      to_end = node.block_type? && node.loc.end ? r.end_pos - 1 : r.end_pos
      kids = node.children.select { |c| c.is_a?(CSSLinter::AST::Node) && !(c.error_type? && c.children[0] == :unclosed_block) }
      pos = from
      kids.each do |c|
        cr = c.loc.expression
        gap = src[pos...cr.begin_pos]
        assert_match GAP, gap, "I2: uncovered text #{gap.inspect} before #{c.type} in #{node.type}"
        pos = cr.end_pos
      end
      gap = src[pos...to_end]
      assert_match GAP, gap, "I2: uncovered text #{gap.inspect} at the end of #{node.type}"
    end
    result.ast.each_node(:rule) do |rule|
      sel, block = rule.children
      gap = src[sel.loc.expression.end_pos...block.loc.expression.begin_pos]
      assert_match GAP, gap, "I2: uncovered text #{gap.inspect} between a selector list and its block"
    end
  end

  def assert_invariants(result)
    assert_lossless(result)
    assert_sound(result)
    assert_covered(result)
  end
end

# Annotated-source cop tests, in the style of RuboCop's `expect_offense` (whose own helper is bound to RSpec).
#
#   expect_offense(Cop, <<~CSS, kind: :component)
#     a { color: red !important; }
#                    ^^^^^^^^^^ Style/Important: color: !important outside base.css
#   CSS
#
# A line of spaces then `^` marks columns on the source line above it; the text after the carets is the full message.
module CopTesting
  Annotated = Struct.new(:source, :expected) # expected: [[line, column, length, message], ...]

  def parse_annotations(text)
    source_lines = []
    expected = []
    text.each_line(chomp: true) do |line|
      if (m = line.match(/\A(\s*)(\^+)(?: (.*))?\z/)) && !source_lines.empty?
        expected << [source_lines.size, m[1].length, m[2].length, m[3].to_s]
      else
        source_lines << line
      end
    end
    Annotated.new(source_lines.join("\n") + "\n", expected)
  end

  def run_cop(cop_class, source, kind: :component, path: "components/test.css", config: CSSLinter::Config.load(nil), autocorrect: false, project: CSSLinter::Project.empty)
    ps = CSSLinter::ProcessedSource.new(source, path: path, rel: path, kind: kind)
    commissioner = CSSLinter::Commissioner.new(config, cop_classes: [cop_class], project: project)
    offenses = commissioner.investigate(ps, autocorrect: autocorrect)
    flunk "cop raised: #{commissioner.errors.map { |e| "#{e.error.class}: #{e.error.message}\n#{e.error.backtrace.first(3).join("\n")}" }.join}" unless commissioner.errors.empty?
    [offenses, commissioner]
  end

  def expect_offense(cop_class, annotated, **opts)
    a = parse_annotations(annotated)
    offenses, = run_cop(cop_class, a.source, **opts)
    got = offenses.map { |o| [o.line, o.column, o.location.size, o.message] }
    assert_equal a.expected.sort, got.sort, "offenses differ.\nsource:\n#{a.source}"
  end

  # expected: [[text under the offense, message without the cop name prefix], ...] in source order. Easier than carets
  # on long lines, and it names what is highlighted.
  def expect_findings(cop_class, source, expected, **opts)
    offenses, = run_cop(cop_class, source, **opts)
    got = offenses.map { |o| [o.location.source, o.message.delete_prefix("#{o.cop_name}: ")] }
    assert_equal expected, got, "source:\n#{source}"
  end

  def expect_no_offenses(cop_class, source, **opts)
    offenses, = run_cop(cop_class, source, **opts)
    assert_empty offenses.map { |o| [o.line, o.column, o.message] }, "expected no offenses in:\n#{source}"
  end

  def expect_correction(cop_class, source, expected, **opts)
    _, commissioner = run_cop(cop_class, source, autocorrect: true, **opts)
    assert_equal expected, commissioner.corrected_source
  end
end
