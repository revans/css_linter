# One cold parse of every Founder Row stylesheet in a fresh process: the number a CLI run pays. Run with and without --yjit.
require "css_linter"
require "benchmark"
files = Dir["#{ENV.fetch('CORPUS', '/home/rre/Work/mrgrampz-marketplace/founder-row/founder_row/app/assets/stylesheets')}/**/*.css"].sort
texts = files.map { |f| File.read(f) }
tok = Benchmark.realtime { texts.each { |x| CSSLinter::Syntax::Tokenizer.tokenize(x) } }
all = Benchmark.realtime { texts.each { |x| CSSLinter::Syntax.parse(x) } }
puts "#{files.size} files, #{texts.sum(&:bytesize)} bytes, #{texts.sum { |x| x.count("\n") }} lines | cold tokenize #{(tok * 1000).round} ms | cold parse (includes tokenize again) #{(all * 1000).round} ms"
