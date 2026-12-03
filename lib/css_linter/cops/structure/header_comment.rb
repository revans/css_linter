# frozen_string_literal: true

module CSSLinter
  module Cops
    module Structure
      # Skill: css-architecture. A file opens with `/* name (kind): purpose. */`, so a reader (or an agent) knows
      # what it is before reading it. kind is component, core, layout or page.
      class HeaderComment < Cop
        skip_kinds :legacy

        def investigate
          name = FileAnatomy.name_of(processed_source.rel)
          word = FileAnatomy::HEADER_WORD[processed_source.kind]
          text = processed_source.text.lstrip
          if text.start_with?("/*")
            header = text[%r{\A/\*(.*?)\*/}m, 1].to_s
            return if header.match?(/\A\s*#{Regexp.escape(name)}\s*\(#{Regexp.escape(word)}\)\s*:\s*\S/)

            add_offense(first_comment_range || file_start, message: "the first comment should read `#{name} (#{word}): purpose.`")
          else
            add_offense(file_start, message: "the file should open with a header comment: `#{name} (#{word}): purpose.`")
          end
        end

        private

        def first_comment_range
          c = processed_source.ast.children.first
          c&.comment_type? ? c.loc.expression : nil
        end
      end
    end
  end
end
