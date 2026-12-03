require "css_linter"
files = Dir["/home/rre/Work/mrgrampz-marketplace/founder-row/founder_row/app/assets/stylesheets/**/*.css"] + Dir["/home/rre/Work/mrgrampz-marketplace/agentic-teams/**/*.css"].reject { |f| f.include?("node_modules") }
shapes = Hash.new { |h, k| h[k] = [0, nil] }
files.each do |f|
  r = CSSLinter::Syntax.parse(File.read(f))
  r.ast.each_descendant(:at_rule) do |a|
    name, prelude, block = a.children
    sig = prelude.children.map { |c| c.type == :function ? "function:#{c.children[0]}" : c.type }.join(" ")
    key = "@#{name} [#{sig}] #{block ? 'block' : 'statement'}"
    shapes[key][0] += 1; shapes[key][1] ||= a.source.lines.first.strip[0, 70]
  end
end
shapes.sort_by { |k, _| k }.each { |k, (n, ex)| puts "#{n.to_s.rjust(5)}  #{k.ljust(60)} e.g. #{ex}" }
puts "files: #{files.size}"
