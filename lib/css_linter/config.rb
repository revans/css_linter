# frozen_string_literal: true

require "yaml"

module CSSLinter
  class ConfigError < StandardError; end

  # .css_linter.yml, read with RuboCop's ConfigLoader so the file means what a .rubocop.yml means (inherit_from,
  # inherit_mode, inherit_gem, per-cop Enabled/Include/Exclude). The four rules from spike S-B are applied here:
  #  1. ignore_unrecognized_cops = true, and we validate cop names against our own registry;
  #  2. load with the cwd set to the config's folder so Include/Exclude globs are absolute, then reset RuboCop's
  #     memoized pwd (process-global: load the config once, before any parallel work);
  #  3. lists replace unless `inherit_mode merge` names them;
  #  4. the shipped default has no `plugins:` / `require:`; a project's missing gem is reported, not raised.
  class Config
    DEFAULT_PATH = File.expand_path("../../config/default.yml", __dir__)
    FILENAME = ".css_linter.yml"
    GENERAL_KEYS = %w[AllCops inherit_from inherit_mode inherit_gem root legacy unloaded].freeze

    attr_reader :path, :dir

    # path: a config file, or nil for the defaults only (then `dir` is the current directory).
    def self.load(path = nil)
      RuboCop::ConfigLoader.ignore_unrecognized_cops = true
      default = read(DEFAULT_PATH)
      return new(default, nil, Dir.pwd) unless path

      path = File.expand_path(path)
      raise ConfigError, "no such config file: #{path}" unless File.file?(path)

      mine = read(path)
      derived = mine.to_h
      merged = RuboCop::ConfigLoaderResolver.new.merge(default.to_h, derived, inherit_mode: derived["inherit_mode"])
      new(absolutize(merged, File.dirname(path)), path, File.dirname(path))
    rescue LoadError, RuboCop::ValidationError, Psych::SyntaxError => e
      raise ConfigError, "#{path || DEFAULT_PATH}: #{e.class}: #{e.message.lines.first.to_s.strip}"
    end

    # The defaults with `overrides` (a Hash, string keys) laid over them, as if a project file said so.
    def self.from_hash(overrides, dir)
      RuboCop::ConfigLoader.ignore_unrecognized_cops = true
      default = read(DEFAULT_PATH)
      merged = RuboCop::ConfigLoaderResolver.new.merge(default.to_h, overrides, inherit_mode: overrides["inherit_mode"])
      new(absolutize(merged, dir), nil, dir)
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

    def self.read(path)
      Dir.chdir(File.dirname(path)) do
        RuboCop::PathUtil.reset_pwd
        RuboCop::ConfigLoader.load_file(path, check: false)
      end
    ensure
      RuboCop::PathUtil.reset_pwd
    end
    private_class_method :read

    # RuboCop's loader makes Include/Exclude globs absolute only for files a config inherits from. Do the same for
    # the project's own file: a relative glob means "relative to the folder this config is in", not to the cwd.
    def self.absolutize(hash, dir)
      hash.to_h do |key, value|
        next [key, value] unless value.is_a?(Hash)
        fixed = value.to_h do |k, v|
          %w[Include Exclude].include?(k) && v.is_a?(Array) ? [k, v.map { |g| g.is_a?(String) ? File.expand_path(g, dir) : g }] : [k, v]
        end
        [key, fixed]
      end
    end
    private_class_method :absolutize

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
      Array(@hash.dig("AllCops", "Exclude")).any? { |g| RuboCop::PathUtil.match_path?(g.to_s, abs_path) }
    end

    # Per-cop Include/Exclude, same rules.
    def cop_includes_file?(name, abs_path)
      c = for_cop(name)
      inc = Array(c["Include"])
      exc = Array(c["Exclude"])
      (inc.empty? || inc.any? { |g| RuboCop::PathUtil.match_path?(g.to_s, abs_path) }) &&
        exc.none? { |g| RuboCop::PathUtil.match_path?(g.to_s, abs_path) }
    end

    private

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
