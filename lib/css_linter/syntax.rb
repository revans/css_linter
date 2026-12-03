# frozen_string_literal: true

require "rubocop-ast"
require_relative "syntax/tokens"
require_relative "syntax/tokenizer"
require_relative "syntax/offset_map"
require_relative "syntax/buffer"
require_relative "syntax/tree_builder"
require_relative "ast/section_map"

module CSSLinter
  # Parsing, and nothing else. (Not named Parser: inside CSSLinter that would hide the gem's ::Parser.)
  module Syntax
    Result = Struct.new(:ast, :buffer, :tokens, :offsets, :text, :scrubbed, keyword_init: true) do
      # Derived view, built on first use and kept here, never on a node (nodes are frozen).
      def sections = (@sections ||= AST::SectionMap.new(ast))
    end

    # Never raises for any String. Invalid UTF-8 is scrubbed first (one U+FFFD per bad sequence), as RuboCop refuses
    # such files outright; `scrubbed` says it happened, and every offset then refers to the scrubbed text.
    def self.parse(text, path: "(css)")
      scrubbed = !text.valid_encoding? || text.encoding != Encoding::UTF_8
      text = text.dup.force_encoding(Encoding::UTF_8).scrub if scrubbed
      tokens = Tokenizer.tokenize(text)
      offsets = OffsetMap.new(tokens.bytes)
      buffer = Buffer.new(path, source: text)
      ast = TreeBuilder.new(tokens, buffer, offsets).build
      Result.new(ast: ast, buffer: buffer, tokens: tokens, offsets: offsets, text: text, scrubbed: scrubbed)
    end
  end
end
