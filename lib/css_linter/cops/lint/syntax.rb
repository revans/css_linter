# frozen_string_literal: true

module CSSLinter
  module Cops
    module Lint
      # The old `parse` rule: unclosed `{`, stray `}`, unclosed comment. Also reports a selector part no browser can
      # read (a stray `)`), which the old tool did not.
      class Syntax < Cop
        MESSAGES = {
          unclosed_block: "unclosed `{`: the block runs to the end of the file",
          unexpected_close: "stray `}` with no opening `{`",
          unclosed_comment: "unclosed comment: it swallows the rest of the file",
          bad_declaration: "not a declaration: expected `property: value`",
          bad_rule: "not a rule: expected a selector and `{ ... }`",
          bad_url: "unreadable url()",
          too_deep: "nested more than 256 levels deep; the rest is not checked",
          cdo_cdc: "`<!--` or `-->` in a stylesheet"
        }.freeze

        def on_error(node)
          reason = node.children[0]
          # An unclosed block is reported at its opening brace, where a person looks for it.
          range = reason == :unclosed_block ? node.parent.loc.begin : node.loc.expression
          add_offense(range, message: MESSAGES.fetch(reason, reason.to_s), severity: :error)
        end

        def on_invalid_part(node)
          add_offense(node, message: "`#{node.source}` cannot be part of a selector: a browser drops the whole rule", severity: :error)
        end
      end
    end
  end
end
