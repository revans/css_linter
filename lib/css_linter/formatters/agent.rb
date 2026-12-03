# frozen_string_literal: true

require "json"

module CSSLinter
  module Formatters
    # What the design team's agents read: findings grouped by cop and file, and as the LAST line one JSON object
    # {"status":"ok"|"failed","detail":"...", ...}. Shape taken from bin/design-system-check (docs/design-system-tools.md).
    # The baseline is Phase 4; until then every finding is above it.
    class Agent < RuboCop::Formatter::BaseFormatter
      LIMIT = 15

      attr_accessor :root, :kinds, :show_all, :errors

      def started(target_files)
        @count = target_files.size
        @by_cop = Hash.new { |h, k| h[k] = Hash.new { |hh, kk| hh[kk] = [] } }
      end

      def file_finished(file, offenses)
        offenses.each { |o| @by_cop[o.cop_name][file] << o }
      end

      def finished(_files)
        kind_text = (kinds || {}).sort_by { |k, _| k.to_s }.map { |k, c| "#{k} #{c}" }.join(", ")
        output.puts "css_linter: #{@count} stylesheets#{root ? " under #{root}" : ''} (#{kind_text})"
        total = 0
        places = 0
        @by_cop.sort.each do |cop, per_file|
          per_file.sort.each do |file, offs|
            total += offs.size
            places += 1
            output.puts "#{file}: #{cop} #{offs.size}"
            (show_all ? offs : offs.first(LIMIT)).each { |o| output.puts "  #{file}:#{o.line}  #{o.message.delete_prefix("#{cop}: ")}" }
            output.puts "  ... #{offs.size - LIMIT} more (use --all)" if !show_all && offs.size > LIMIT
          end
        end
        Array(errors).each { |e| output.puts "internal error in #{e.cop_name} on #{e.path}: #{e.error.class}: #{e.error.message}" }
        output.puts "Not checked here: contrast, and whether two mechanisms express one state (read the diff for those)."
        if total.zero? && Array(errors).empty?
          output.puts JSON.generate({ status: "ok", detail: "nothing above the baseline (0 counted, 0 lowerable)", counted: 0, over: 0 })
        else
          detail = "#{total} finding#{total == 1 ? '' : 's'} above the baseline in #{places} place#{places == 1 ? '' : 's'}"
          detail += "; #{errors.size} internal error#{errors.size == 1 ? '' : 's'}" unless Array(errors).empty?
          output.puts JSON.generate({ status: "failed", detail: detail, counted: total, over: total })
        end
      end
    end
  end
end
