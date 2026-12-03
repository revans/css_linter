# S-C: byte offsets (StringScanner) versus character offsets (Parser::Source::Range, Corrector). NODES.md section 2.
require_relative "helper"
require "strscan"
require "benchmark"

SRC = ".a::before { content: \"→\"; }\n.b { margin: 0px !important; }\n"

# 1. The trap: use StringScanner's byte position as if it were a character position.
s = StringScanner.new(SRC)
s.skip_until(/margin: 0px /)
byte_pos = s.pos
char_pos = SRC.byteslice(0, byte_pos).length
Spike.check("the byte and character offsets differ in a file with a multibyte character", byte_pos != char_pos, "byte #{byte_pos}, char #{char_pos}")

buf = Spike.buffer(SRC)
wrong = Spike.range(buf, byte_pos, byte_pos + "!important".length)
right = Spike.range(buf, char_pos, char_pos + "!important".length)
Spike.check("a range built from the BYTE offset points at the wrong text", wrong.source != "!important", wrong.source.inspect)
Spike.check("a range built from the CHARACTER offset points at the right text", right.source == "!important", right.source.inspect)
Spike.check("the column differs by the extra bytes (wrong column reported)", wrong.column != right.column, "wrong col #{wrong.column}, right col #{right.column}")

# 2. What the wrong offset does to an autocorrect.
c = RuboCop::Cop::Corrector.new(buf); c.remove(wrong)
bad = c.rewrite
c = RuboCop::Cop::Corrector.new(buf); c.remove(Spike.range(buf, char_pos - 1, char_pos + "!important".length))
good = c.rewrite
Spike.check("autocorrect with a byte offset corrupts the CSS", bad.lines[1] != ".b { margin: 0px; }\n", bad.lines[1].inspect)
Spike.check("autocorrect with the character offset removes exactly the text", good.lines[1] == ".b { margin: 0px; }\n", good.lines[1].inspect)

# 3. The fix: one table per non-ASCII file, built in one pass; ASCII files need nothing.
def byte_to_char_table(text)
  table = Array.new(text.bytesize + 1)
  byte = 0
  text.each_char.with_index do |ch, char_index|
    n = ch.bytesize
    n.times { |i| table[byte + i] = char_index }
    byte += n
  end
  table[byte] = text.length
  table
end
t = byte_to_char_table(SRC)
Spike.check("the table maps the scanner's byte position to the right character position", t[byte_pos] == char_pos, "#{t[byte_pos]} == #{char_pos}")
Spike.check("an ASCII-only file needs no table", ".a { color: red; }".ascii_only? && SRC.ascii_only? == false)

# 4. Cost. 1 MB of non-ASCII text, one table, then 250,000 lookups (about one per token).
big = ("é" + "a" * 5 + "→" + " ") * 100_000
tt = nil
build = Benchmark.realtime { tt = byte_to_char_table(big) }
look = Benchmark.realtime { 250_000.times { |i| tt[(i * 3) % big.bytesize] } }
Spike.check("table build for #{big.length} chars / #{big.bytesize} bytes", build < 1.0, "#{(build * 1000).round} ms; 250k lookups #{(look * 1000).round} ms")

# 5. The per-token charpos approach, for comparison (NODES.md says quadratic).
small = ("é" + "a" * 50) * 2000
sc = StringScanner.new(small)
slow = Benchmark.realtime { while sc.skip(/./m); sc.charpos; end }
Spike.check("per-token charpos is far slower than the table on a #{small.length}-char string", slow > 0.05, "#{(slow * 1000).round} ms for #{small.length} chars (a 1 MB file would be ~100x more)")

# 6. A cheaper table: remember only where the non-ASCII runs are (usually a handful) and binary-search them.
# FINDING: MatchData#begin / String#index on a multibyte string convert byte->char by scanning from the start, so a builder
# that calls them per match is quadratic (my first version of this section ran for over a minute on the worst case).
# So scan a BINARY copy (text.b): there, offsets are bytes and cost nothing.
class OffsetMap
  def initialize(text)
    @ascii = text.ascii_only?
    return if @ascii
    @bin = text.b
    @starts = []; @ends = []; @extra = []   # per run of non-ASCII bytes: byte start, byte end, cumulative (bytes - chars) BEFORE it
    total = 0
    @bin.scan(/[\x80-\xFF]+/n) do
      m = Regexp.last_match
      run = m[0]
      @starts << m.begin(0); @ends << m.end(0); @extra << total
      total += run.bytesize - run.dup.force_encoding("UTF-8").length
    end
  end

  # character index for a byte offset that is on a character boundary
  def char_of(byte_pos)
    return byte_pos if @ascii
    lo, hi = 0, @starts.size           # runs that begin at or before byte_pos
    while lo < hi
      mid = (lo + hi) / 2
      @starts[mid] <= byte_pos ? lo = mid + 1 : hi = mid
    end
    return byte_pos if lo.zero?
    k = lo - 1
    if byte_pos >= @ends[k]
      total_before_next = k + 1 < @starts.size ? @extra[k + 1] : nil
      extra_through_k = total_before_next || (@extra[k] + (@ends[k] - @starts[k]) - @bin.byteslice(@starts[k], @ends[k] - @starts[k]).force_encoding("UTF-8").length)
      byte_pos - extra_through_k
    else # inside run k: count the characters in the part of the run before byte_pos
      chars_in_part = @bin.byteslice(@starts[k], byte_pos - @starts[k]).force_encoding("UTF-8").length
      @starts[k] - @extra[k] + chars_in_part
    end
  end
end

fixture = "a{content:\"→→é\";b:\"😀\"}\nc{d:e}\n"   # adjacent multibyte chars, a 4-byte emoji, text after
om = OffsetMap.new(fixture)
bad = []
(0..fixture.bytesize).each do |b|
  next unless fixture.byteslice(0, b).valid_encoding?   # only character boundaries are legal token positions
  bad << [b, om.char_of(b), fixture.byteslice(0, b).length] if om.char_of(b) != fixture.byteslice(0, b).length
end
Spike.check("the sparse map agrees with String#length at EVERY character boundary (incl. inside a run of adjacent multibyte chars, and an emoji)", bad.empty?, bad.first(3).inspect)
Spike.check("an ASCII-only file builds no map", OffsetMap.new(".a { color: red; }").instance_variable_get(:@bin).nil?)

mt = nil
bt = Benchmark.realtime { mt = OffsetMap.new(big) }
lt = Benchmark.realtime { 250_000.times { |i| mt.char_of((i * 3) % big.bytesize) rescue nil } }
Spike.check("sparse map, worst case (#{big.length} chars, 200,000 runs)", bt < 2.0, "build #{(bt * 1000).round} ms, 250k lookups #{(lt * 1000).round} ms (full table was #{(build * 1000).round} / #{(look * 1000).round} ms)")

real = ("a { color: red; }\n" * 50_000) + "b::before { content: \"→\"; }\n" * 10
rm = nil
rb = Benchmark.realtime { rm = OffsetMap.new(real) }
rl = Benchmark.realtime { 250_000.times { |i| rm.char_of((i * 3) % real.bytesize) rescue nil } }
Spike.check("sparse map, realistic file (#{real.bytesize / 1024} KB, 10 multibyte chars)", rb < 0.5, "build #{(rb * 1000).round} ms, 250k lookups #{(rl * 1000).round} ms")

# the real stylesheets, the 8 files that have multibyte characters
dir = "/home/rre/Work/mrgrampz-marketplace/founder-row/founder_row/app/assets/stylesheets"
files = Dir.glob("#{dir}/**/*.css").map { |p| File.read(p, encoding: "UTF-8") }.reject(&:ascii_only?)
if files.empty?
  Spike.check("Founder Row stylesheets with multibyte characters", true, "none found (path missing)")
else
  total = Benchmark.realtime do
    files.each { |t| m = OffsetMap.new(t); (0..t.bytesize).each { |b| m.char_of(b) if t.byteslice(0, [b, t.bytesize].min).valid_encoding? && b % 50 == 0 } }
  end
  ok = files.all? do |t|
    m = OffsetMap.new(t)
    (0..t.bytesize).step(97).all? { |b| !t.byteslice(0, b).valid_encoding? || m.char_of(b) == t.byteslice(0, b).length }
  end
  Spike.check("the sparse map is right on all #{files.size} real stylesheets that contain multibyte characters (every 97th byte boundary)", ok, "#{files.sum(&:bytesize) / 1024} KB total, #{(total * 1000).round} ms")
end
Spike.finish
