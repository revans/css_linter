# frozen_string_literal: true

require "yaml"
require "erb"

module CSSLinter
  class ConfigError < StandardError; end

  # .css_linter.yml with the meaning a .rubocop.yml has: `inherit_from` (files, relative to the file that names them),
  # `inherit_gem`, `inherit_mode` (`merge` / `override` lists, at the top and per cop), per-cop Enabled/Include/Exclude.
  # Read here, in about a hundred lines, instead of by RuboCop's ConfigLoader: that needs `require "rubocop"`, which costs
  # about 130 ms of every run (spike S-B had accepted it; it is not needed). `test/framework/config_oracle_test.rb` compares
  # this loader with RuboCop's on the cases that matter.
  #  1. Include/Exclude globs are made absolute against the folder of the file that wrote them;
  #  2. lists replace unless `inherit_mode` names them in `merge`;
  #  3. the shipped default has no `plugins:` / `require:`; a project's `plugins:`/`require:` are not run;
  #  4. cop names are validated against our own registry.
  class Config
    DEFAULT_PATH = File.expand_path("../../config/default.yml", __dir__)
    FILENAME = ".css_linter.yml"
    GENERAL_KEYS = %w[AllCops inherit_from inherit_mode inherit_gem root legacy unloaded].freeze

    attr_reader :path, :dir

    # path: a config file, or nil for the defaults only (then `dir` is the current directory).
    def self.load(path = nil)
      default = read(DEFAULT_PATH)
      return new(default, nil, Dir.pwd) unless path

      path = File.expand_path(path)
      raise ConfigError, "no such config file: #{path}" unless File.file?(path)

      new(merge(default, read(path), (read(path)["inherit_mode"])), path, File.dirname(path))
    end

    # The defaults with `overrides` (a Hash, string keys) laid over them, as if a project file said so.
    def self.from_hash(overrides, dir)
      default = read(DEFAULT_PATH)
      new(merge(default, absolutize(overrides, dir), overrides["inherit_mode"]), nil, dir)
    end

    # Looks for .css_linter.yml in `from` and its parents.
    def self.discover(from = Dir.pwd)
      dir = File.expand_path(from)
      loop do
        candidate = File.join(dir, FILENAME)
        return candidate if File.file?(candidate)

        parent = File.dirname(dir)
        return nil if parent == dir

        dir = parent
      end
    end

    # One file with everything it inherits laid under it: a Hash. Include/Exclude are absolute.
    def self.read(path, seen = [])
      raise ConfigError, "#{path}: inherit_from loops back to a file already read" if seen.include?(path)

      hash = parse(path)
      dir = File.dirname(path)
      bases = Array(hash.delete("inherit_from")).map { |f| File.expand_path(f.to_s, dir) }
      bases = gem_paths(hash.delete("inherit_gem")) + bases
      own = absolutize(hash, dir)
      base = bases.reduce({}) do |acc, f|
        raise ConfigError, "#{path}: inherited file #{f} does not exist" unless File.file?(f)

        merge(acc, read(f, seen + [path]), nil)
      end
      merge(base, own, own["inherit_mode"])
    rescue Psych::SyntaxError, Psych::DisallowedClass, Psych::BadAlias => e
      raise ConfigError, "#{path}: #{e.class}: #{e.message.lines.first.to_s.strip}"
    end

    def self.parse(path)
      text = File.read(path)
      text = Dir.chdir(File.dirname(path)) { ERB.new(text).result } if text.include?("<%")
      hash = YAML.safe_load(text, aliases: true) || {}
      raise ConfigError, "#{path}: malformed configuration (expected a mapping)" unless hash.is_a?(Hash)

      hash
    end

    # inherit_gem: { gem_name => path or [paths] }: the files come first, so the local settings override them.
    def self.gem_paths(inherit_gem)
      (inherit_gem || {}).flat_map do |name, rel|
        dir = Gem::Specification.find_by_name(name).gem_dir
        Array(rel).map { |r| File.join(dir, r) }
      rescue Gem::LoadError => e
        raise ConfigError, "inherit_gem: unable to find gem #{name}; is it installed? #{e.message.lines.first.to_s.strip}"
      end
    end

    # Include/Exclude globs written in a file mean "relative to that file's folder".
    def self.absolutize(hash, dir)
      hash.to_h do |key, value|
        next [key, value] unless value.is_a?(Hash)

        fixed = value.to_h do |k, v|
          %w[Include Exclude].include?(k) && v.is_a?(Array) ? [k, v.map { |g| g.is_a?(String) ? File.expand_path(g, dir) : g }] : [k, v]
        end
        [key, fixed]
      end
    end

    # Deep merge, the derived hash winning. A list replaces the base's unless `inherit_mode` names its key under `merge`
    # (in the derived hash, else the base, else `root_mode`), when the two are joined; `override` always replaces.
    def self.merge(base, derived, root_mode)
      result = base.merge(derived)
      (base.keys & derived.keys).each do |key|
        if base[key].is_a?(Hash) && derived[key].is_a?(Hash)
          mode = derived[key]["inherit_mode"] || root_mode
          result[key] = merge(base[key], derived[key], mode)
        elsif (base[key].is_a?(Array) || derived[key].is_a?(Array)) && union?(derived, base, root_mode, key)
          result[key] = Array(base[key]) | Array(derived[key])
        end
      end
      result
    end

    def self.union?(derived, base, root_mode, key)
      [derived["inherit_mode"], base["inherit_mode"]].each do |mode|
        return false if Array(mode&.dig("override")).include?(key)
        return true if Array(mode&.dig("merge")).include?(key)
      end
      Array(root_mode&.dig("merge")).include?(key) && !Array(root_mode&.dig("override")).include?(key)
    end

    def initialize(hash, path, dir)
      @hash = hash.to_h.freeze
      @path = path
      @dir = dir
      validate!
    end

    def root = File.expand_path(@hash.fetch("root", "."), dir)
    def legacy = Array(@hash["legacy"])
    def unloaded = Array(@hash["unloaded"])
    def for_cop(name) = @hash[name].is_a?(Hash) ? @hash[name] : {}
    def enabled?(name) = for_cop(name)["Enabled"] != false

    # AllCops: Exclude, as absolute globs (the loader made them absolute against this file's folder).
    def file_excluded?(abs_path)
      Array(@hash.dig("AllCops", "Exclude")).any? { |g| match_path?(g.to_s, abs_path) }
    end

    # Per-cop Include/Exclude, same rules.
    def cop_includes_file?(name, abs_path)
      c = for_cop(name)
      inc = Array(c["Include"])
      exc = Array(c["Exclude"])
      (inc.empty? || inc.any? { |g| match_path?(g.to_s, abs_path) }) &&
        exc.none? { |g| match_path?(g.to_s, abs_path) }
    end

    private

    # A path equal to the pattern, or a glob that matches it (`**`, `{a,b}`).
    def match_path?(pattern, path) = pattern == path || (pattern.match?(/[*{\[?]/) && File.fnmatch?(pattern, path, File::FNM_PATHNAME | File::FNM_EXTGLOB))

    def validate!
      cop_like = @hash.keys.select { |k| k.include?("/") }
      unknown = cop_like.reject { |k| Registry.known?(k) }
      unless unknown.empty?
        raise ConfigError, "#{path || 'config'}: unknown cop #{unknown.map { |u| "`#{u}`" }.join(', ')}. Known: #{Registry.names.join(', ')}"
      end
      stray = @hash.keys.reject { |k| k.include?("/") || GENERAL_KEYS.include?(k) }
      raise ConfigError, "#{path || 'config'}: unknown setting #{stray.map { |u| "`#{u}`" }.join(', ')}" unless stray.empty?
    end
  end
end
