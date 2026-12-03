# frozen_string_literal: true

module CSSLinter
  module Cops
    module Structure
      # Skill: css-architecture. A file has its section markers, `/* @name */`, for its kind: all present, none
      # unknown, none twice, in the kind's order, at the top level. tokens.css is also introduced by a contents
      # comment before the first section that lists every section.
      class Sections < Cop
        skip_kinds :legacy

        def investigate
          kind = processed_source.kind
          expected = FileAnatomy::SECTIONS[kind]
          markers = processed_source.sections.markers
          seen = markers.map(&:name)

          (expected - seen).each { |s| add_offense(file_start, message: "missing section marker /* @#{s} */") } unless processed_source.proposed?
          markers.each do |m|
            unless expected.include?(m.name)
              add_offense(marker_range(m), message: "unknown section @#{m.name} (this kind of file has: #{expected.map { |s| "@#{s}" }.join(', ')})")
            end
            if m.depth.positive? && kind != :tokens
              add_offense(marker_range(m), message: "section marker @#{m.name} should sit at the top level of the file, not inside a rule")
            end
          end
          seen.tally.select { |_, c| c > 1 }.each_key { |s| add_offense(file_start, message: "section @#{s} appears more than once") }
          order = seen.select { |s| expected.include?(s) }.uniq
          in_order = expected.select { |s| order.include?(s) }
          add_offense(file_start, message: "sections are out of order: expected #{in_order.map { |s| "@#{s}" }.join(', ')}") if order != in_order

          contents_comment(markers, expected) if kind == :tokens && !processed_source.proposed?
        end

        private

        def marker_range(marker) = ::Parser::Source::Range.new(processed_source.buffer, marker.begin_pos, marker.begin_pos + 1)

        def contents_comment(markers, expected)
          first = markers.min_by(&:begin_pos)
          toc = first ? processed_source.comments.select { |c| c.loc.expression.begin_pos < first.begin_pos }.map { |c| c.children[0] }.join(" ") : ""
          missing = expected.reject { |s| toc.include?("@#{s}") }
          add_offense(file_start, message: "the contents comment before the first section should list #{missing.map { |s| "@#{s}" }.join(', ')}") unless missing.empty?
        end
      end
    end
  end
end
