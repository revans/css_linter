# frozen_string_literal: true

require "json"

module CSSLinter
  module Formatters
    # What the design team's agents read: the places above the baseline, grouped by cop and file, and as the LAST line one
    # JSON object {"status":"ok"|"failed","detail":"...","counted":N,"over":N}. Shape taken from bin/design-system-check.
    # The runner hands it only the offenses in places above the baseline, and a Summary of the counts.
    class Agent
      LIMIT = 15
      Summary = Struct.new(:result, :by_rel, :overlay_files, :baseline_name, keyword_init: true)

      attr_accessor :root, :kinds, :show_all, :errors, :summary
      attr_reader :output

      def initialize(output = $stdout)
        @output = output
      end

      def file_started(_file, _options = {}); end

      def started(target_files)
        @count = target_files.size
        @by_cop = Hash.new { |h, k| h[k] = Hash.new { |hh, kk| hh[kk] = [] } }
      end

      def file_finished(file, offenses)
        offenses.each { |o| @by_cop[o.cop_name][file] << o }
      end

      def finished(_files)
        result = summary.result
        kind_text = (kinds || {}).sort_by { |k, _| k.to_s }.map { |k, c| "#{k} #{c}" }.join(", ")
        overlay = summary.overlay_files
        output.puts "css_linter: #{@count} stylesheets#{root ? " under #{root}" : ''} (#{kind_text})" \
                    "#{overlay ? "; checking #{overlay} proposed file#{overlay == 1 ? '' : 's'}, baseline zero" : ''}"
        rel_to_shown = summary.by_rel.invert
        result.over.sort.each do |cop, per_file|
          per_file.sort.each do |rel, (now, was)|
            file = rel_to_shown.fetch(rel, rel)
            output.puts "#{file}: #{cop} #{now}#{was.positive? ? " (baseline #{was})" : ''}"
            offs = @by_cop.dig(cop, file) || []
            (show_all ? offs : offs.first(LIMIT)).each { |o| output.puts "  #{file}:#{o.line}  #{o.message.delete_prefix("#{cop}: ")}" }
            output.puts "  ... #{offs.size - LIMIT} more (use --all)" if !show_all && offs.size > LIMIT
            output.puts "  #{now} style rules, baseline #{was}: rules were added to a legacy file" if cop == Runner::LEGACY_RULES
          end
        end
        Array(errors).each { |e| output.puts "internal error in #{e.cop_name} on #{e.path}: #{e.error.class}: #{e.error.message}" }
        output.puts "The baseline can be lowered by #{result.lowerable}: run css_linter --ratchet." if result.lowerable.positive?
        output.puts "Not checked here: contrast, and whether two mechanisms express one state (read the diff for those)."
        output.puts JSON.generate(last_line(result))
      end

      private

      def last_line(result)
        over = result.over_total
        errs = Array(errors).size
        if over.zero? && errs.zero?
          { status: "ok", detail: "nothing above the baseline (#{result.counted} counted, #{result.lowerable} lowerable)", counted: result.counted, over: 0 }
        else
          places = result.over.sum { |_, per_file| per_file.size }
          detail = "#{over} finding#{over == 1 ? '' : 's'} above the baseline in #{places} place#{places == 1 ? '' : 's'}"
          detail += "; #{errs} internal error#{errs == 1 ? '' : 's'}" unless errs.zero?
          { status: "failed", detail: detail, counted: result.counted, over: over }
        end
      end
    end
  end
end
