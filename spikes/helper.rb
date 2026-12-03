# Shared by the Phase 0 spikes. Run any spike with:  RUBY=/path/to/ruby spikes/run_all.sh
require "rubocop"
require "stringio"
require "tmpdir"
require "fileutils"

module Spike
  RESULTS = []

  def self.check(name, ok, detail = nil)
    RESULTS << [name, ok, detail]
    puts "#{ok ? 'PASS' : 'FAIL'}  #{name}#{detail ? "  -- #{detail}" : ''}"
  end

  # Run a block; a raised error is a FAIL with its message, not a crash of the whole spike.
  def self.try(name)
    result = yield
    check(name, result == true || (result != false && !result.nil?), result.is_a?(String) ? result : nil)
  rescue StandardError, NotImplementedError => e
    check(name, false, "#{e.class}: #{e.message.lines.first.to_s.strip[0, 160]}")
  rescue LoadError => e
    check(name, false, "LoadError: #{e.message.lines.first.to_s.strip[0, 160]}")
  rescue SystemExit => e
    # A precaution: some code paths call exit. (The silent death I first blamed on this was really an uncaught LoadError.)
    check(name, false, "SystemExit status #{e.status} (the process tried to exit)")
  end

  # Not a pass/fail: a fact worth recording that depends on the machine.
  def self.info(name)
    detail = begin
      yield
    rescue Exception => e # rubocop:disable Lint/RescueException
      "#{e.class}: #{e.message.lines.first.to_s.strip[0, 140]}"
    end
    puts "INFO  #{name}  -- #{detail}"
  end

  def self.finish
    failed = RESULTS.count { |_, ok, _| !ok }
    puts "\n#{RESULTS.size - failed}/#{RESULTS.size} checks passed"
    exit(failed.zero? ? 0 : 1)
  end

  def self.buffer(source, name = "a.css") = Parser::Source::Buffer.new(name, source: source)
  def self.range(buf, from, to) = Parser::Source::Range.new(buf, from, to)

  puts "ruby #{RUBY_VERSION}  rubocop #{RuboCop::Version::STRING}  rubocop-ast #{RuboCop::AST::Version::STRING}  parser #{Parser::VERSION}"
end
