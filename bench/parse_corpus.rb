require "css_linter"
require "benchmark"
files = Dir["/home/rre/Work/mrgrampz-marketplace/founder-row/founder_row/app/assets/stylesheets/**/*.css"].sort
texts = files.map { |f| File.read(f) }
T = CSSLinter::Syntax
def best(n = 5) = Array.new(n) { GC.start; Benchmark.realtime { yield } }.min
tok = nil
t_tok = best { tok = texts.map { |x| T::Tokenizer.tokenize(x) } }
t_all = best { texts.map { |x| T.parse(x) } }
bufs = texts.map { |x| ::Parser::Source::Buffer.new("x", source: x) }
t_buf = best { texts.map { |x| ::Parser::Source::Buffer.new("x", source: x) } }
t_off = best { tok.map { |t| T::OffsetMap.new(t.bytes) } }
t_match = nil
puts "tokenize #{(t_tok*1000).round} ms | buffer #{(t_buf*1000).round} | offsetmap #{(t_off*1000).round} | whole parse #{(t_all*1000).round} ms (best of 5, one process)"
puts "tokens #{tok.sum(&:size)}"
GC.disable
t = Benchmark.realtime { texts.map { |x| T.parse(x) } }
puts "whole parse with GC off: #{(t*1000).round} ms"
GC.enable
r = Benchmark.realtime { 1.times { texts.each { |x| T.parse(x) } } }
puts "single pass: #{(r*1000).round} ms"
