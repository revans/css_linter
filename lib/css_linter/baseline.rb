# frozen_string_literal: true

module CSSLinter
  # Counts per rule and per file, and the file that records them. A run fails only where a count is above the
  # baseline; a place with no entry has a baseline of zero, so a clean system stays clean. `--ratchet` lowers the
  # baseline to today's counts and never raises it. The file format is the design team's `check-baseline.json`:
  #   { "version": 1, "counts": { "<rule>": { "<file>": n } } }
  class Baseline
    class Invalid < StandardError; end

    attr_reader :counts, :path

    def initialize(counts = {}, path: nil)
      @counts = counts
      @path = path
    end

    def self.read(path)
      return new({}, path: path) unless File.exist?(path)

      new(JSON.parse(File.read(path)).fetch("counts", {}), path: path)
    rescue JSON::ParserError => e
      raise Invalid, "#{path} is not valid JSON: #{e.message[0, 80]}"
    end

    def self.write(path, counts)
      File.write(path, JSON.pretty_generate({ "version" => 1, "counts" => counts }) + "\n")
    end

    def was(rule, file) = counts.dig(rule, file).to_i

    # { rule => { file => [now, was] } } for every place where now is above the baseline.
    def over(now_counts)
      out = Hash.new { |h, k| h[k] = {} }
      now_counts.each { |rule, per_file| per_file.each { |file, now| out[rule][file] = [now, was(rule, file)] if now > was(rule, file) } }
      out
    end

    # How much the baseline could drop to match today.
    def lowerable(now_counts) = counts.sum { |rule, per_file| per_file.sum { |file, was| [was - now_counts.dig(rule, file).to_i, 0].max } }

    # [new counts, how much it dropped by]
    def ratcheted(now_counts)
      lowered = 0
      fresh = {}
      counts.each do |rule, per_file|
        per_file.each do |file, was|
          keep = [was, now_counts.dig(rule, file).to_i].min
          lowered += was - keep
          (fresh[rule] ||= {})[file] = keep if keep.positive?
        end
      end
      [fresh, lowered]
    end
  end
end
