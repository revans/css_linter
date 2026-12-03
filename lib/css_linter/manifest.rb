# frozen_string_literal: true

require "json"
require "pathname"

module CSSLinter
  # Writes the one stylesheet that loads a project's design system: the layer order, then every file in its layer.
  # Nobody edits that file by hand; change a file, run this again. Ported from the design team's
  # `bin/design-system-manifest` (same flags, same output, same JSON last line), so the gem needs nothing from the team.
  #
  #   Rails app (Propshaft): app/assets/stylesheets/application.css      Plain HTML: design_system/index.css
  #
  #   design-system-manifest [--dir PROJECT] [--root DIR] [--manifest FILE] [--check] [--force] [--load-all]
  #
  # Which layer a file goes in is decided by where it is (core/tokens.css -> tokens ... anything else -> legacy);
  # `legacy` and `unloaded` in <root>/check.json change that. Only the text between the begin and end markers is
  # ours; anything outside them is kept.
  class Manifest
    LAYERS = %w[legacy reset tokens base layout components pages].freeze
    BEGIN_MARK = "/* design-system-manifest:begin"
    END_MARK = "/* design-system-manifest:end */"

    class Finish < StandardError
      attr_reader :status, :detail, :extra

      def initialize(status, detail, extra = {})
        super(detail)
        @status = status
        @detail = detail
        @extra = extra
      end

      def to_json_line = JSON.generate({ status: status, detail: detail }.merge(extra))
      def ok? = status == "ok"
    end

    # The result of a run as { status:, detail: }, without printing. Used by the design-system-check shim.
    def self.check(dir:, root:)
      new(["--dir", dir, "--root", root, "--check"]).execute
      { "status" => "ok", "detail" => "" }
    rescue Finish => e
      { "status" => e.status, "detail" => e.detail }
    end

    # Run as a command: prints the JSON line, returns the exit status.
    def self.run(argv, out: $stdout)
      new(argv).execute
      0
    rescue Finish => e
      out.puts e.to_json_line
      e.ok? ? 0 : 1
    end

    def initialize(argv)
      @argv = argv
    end

    def execute
      args = parse_args
      dir = File.expand_path(args["dir"])
      finish("failed", "#{dir} does not exist") unless Dir.exist?(dir)

      root, mode = locate(dir, args["root"])
      finish("failed", "no design system found under #{dir} (looked for app/assets/stylesheets/design_system and design_system)") unless root
      finish("failed", "#{root} does not exist") unless Dir.exist?(root)

      manifest_path = if args["manifest"] then File.expand_path(args["manifest"], dir)
                      elsif mode == :rails then File.expand_path(File.join(root, "..", "application.css"))
                      else File.join(root, "index.css")
                      end

      existing = File.exist?(manifest_path) ? File.read(manifest_path) : nil
      generated_by_us = existing&.include?(BEGIN_MARK) && existing.include?(END_MARK)
      if existing && !generated_by_us && !args["force"] && !args["check"]
        finish("failed", "#{manifest_path} exists and was not written by this tool. Run with --force to replace it; " \
                         "its old @import order is kept for the legacy files, and anything else in it is lost.")
      end

      legacy_globs, unloaded_globs = read_check_json(root)
      block, groups = build(root, manifest_path, existing, legacy_globs, unloaded_globs)
      refuse_unloaded(root, manifest_path, existing, groups) if existing && !generated_by_us && args["force"] && !args["load-all"]

      new_text = if generated_by_us
                   head = existing[0...existing.index(BEGIN_MARK)]
                   tail = existing[(existing.index(END_MARK) + END_MARK.length)..].to_s.sub(/\A\n/, "")
                   head + block + tail
                 else
                   block
                 end

      counts = groups.map { |layer, files| "#{layer} #{files.length}" }.join(", ")
      total = groups.values.sum(&:length)
      rel = Pathname.new(manifest_path).relative_path_from(Pathname.new(dir)).to_s

      if args["check"]
        if existing.nil? then finish("failed", "#{rel} does not exist: run design-system-manifest", stale: true)
        elsif !generated_by_us then finish("failed", "#{rel} was not written by this tool: run design-system-manifest --force", stale: true)
        elsif existing != new_text then finish("failed", "#{rel} is out of date: run design-system-manifest", stale: true)
        else finish("ok", "#{rel} is current (#{total} files: #{counts})")
        end
      end

      if existing == new_text
        finish("ok", "#{rel} already current (#{total} files: #{counts})")
      else
        File.write(manifest_path, new_text)
        finish("ok", "#{rel} written (#{total} files: #{counts})")
      end
    end

    private

    def finish(status, detail, extra = {}) = raise(Finish.new(status, detail, extra))

    def parse_args
      args = { "dir" => Dir.pwd }
      i = 0
      while i < @argv.length
        case @argv[i]
        when "--dir" then args["dir"] = @argv[i + 1]; i += 2
        when "--root" then args["root"] = @argv[i + 1]; i += 2
        when "--manifest" then args["manifest"] = @argv[i + 1]; i += 2
        when "--check" then args["check"] = true; i += 1
        when "--force" then args["force"] = true; i += 1
        when "--load-all" then args["load-all"] = true; i += 1
        else finish("failed", "unknown argument #{@argv[i]}")
        end
      end
      args
    end

    # [root, mode] for a project, or nil.
    def locate(dir, root_arg)
      rails_root = File.join(dir, "app", "assets", "stylesheets", "design_system")
      html_root = File.join(dir, "design_system")
      if root_arg
        root = File.expand_path(root_arg, dir)
        mode = File.basename(File.dirname(root)) == "stylesheets" && File.basename(File.dirname(File.dirname(root))) == "assets" ? :rails : :html
        return [root, mode]
      end
      return [rails_root, :rails] if Dir.exist?(rails_root)
      return [html_root, :html] if Dir.exist?(html_root)

      nil
    end

    def read_check_json(root)
      path = File.join(root, "check.json")
      return [[], []] unless File.exist?(path)

      config = JSON.parse(File.read(path))
      [Array(config["legacy"]), Array(config["unloaded"])]
    rescue JSON::ParserError => e
      finish("failed", "#{path} is not valid JSON: #{e.message[0, 80]}")
    end

    def layer_for(rel, legacy_globs)
      return "legacy" if legacy_globs.any? { |g| File.fnmatch?(g, rel, FileKind::GLOB) }

      case FileKind.for(rel)
      when :tokens then "tokens"
      when :base then "base"
      when :forms, :component then "components"
      when :layout then "layout"
      when :page then "pages"
      else "legacy"
      end
    end

    def imported_paths(text, manifest_dir, root)
      found = []
      text.scan(/@import\s+(?:url\(\s*["']?([^"')]+)["']?\s*\)|["']([^"']+)["'])/) do |a, b|
        path = (a || b).to_s
        next if path.start_with?("http", "//", "data:")

        abs = File.expand_path(path, manifest_dir)
        next unless abs.start_with?(root + "/")

        found << abs.delete_prefix(root + "/")
      end
      found
    end

    def build(root, manifest_path, old_text, legacy_globs, unloaded_globs)
      manifest_dir = File.dirname(manifest_path)
      all = Dir.glob("**/*.css", base: root).sort
      all.reject! { |rel| File.expand_path(File.join(root, rel)) == manifest_path }
      all.reject! { |rel| rel.split("/").any? { |part| part.start_with?(".") } }
      all.reject! { |rel| unloaded_globs.any? { |g| File.fnmatch?(g, rel, FileKind::GLOB) } }

      old_order = old_text ? imported_paths(old_text, manifest_dir, root) : []
      groups = LAYERS.to_h { |name| [name, []] }
      all.each { |rel| groups[layer_for(rel, legacy_globs)] << rel }

      # Between layers the order is explicit; inside one it must not matter, so those files are sorted. The legacy
      # files keep the order the old manifest gave them, because that order can still matter there.
      legacy = groups["legacy"]
      known = old_order.select { |rel| legacy.include?(rel) }.uniq
      groups["legacy"] = known + (legacy - known)

      lines = []
      lines << BEGIN_MARK
      lines << "   Generated by design-system-manifest. Do not edit between the markers: change a file, then run the tool again."
      lines << "   The layer order is written here once. No other file writes @layer. */"
      lines << "@layer #{LAYERS.join(', ')};"
      lines << ""
      LAYERS.each do |layer|
        groups[layer].each do |rel|
          href = Pathname.new(File.join(root, rel)).relative_path_from(Pathname.new(manifest_dir)).to_s
          lines << %(@import url("#{href}") layer(#{layer});)
        end
      end
      lines << END_MARK
      [lines.join("\n") + "\n", groups]
    end

    # Taking over a manifest this tool did not write must not switch on stylesheets that were not loading before.
    def refuse_unloaded(root, manifest_path, existing, groups)
      was_imported = imported_paths(existing, File.dirname(manifest_path), root)
      not_loaded_before = groups["legacy"].reject { |rel| was_imported.include?(rel) }
      return if not_loaded_before.empty?

      shown = not_loaded_before.first(15).map { |rel| "  #{rel}" }.join("\n")
      more = not_loaded_before.length > 15 ? "\n  ... and #{not_loaded_before.length - 15} more" : ""
      finish("failed", "#{not_loaded_before.length} legacy files were not imported by the old manifest, so they are not loading today:\n#{shown}#{more}\n" \
                       "Nothing was written. List them under \"unloaded\" in #{File.basename(root)}/check.json to keep them out, " \
                       "or run again with --force --load-all to load them.")
    end
  end
end
