# frozen_string_literal: true

require "tmpdir"
require "fileutils"

module CSSLinter
  # Proposed files laid over a temporary copy of the real design system, so they are checked against it and nothing in
  # the project is touched. The folder is laid out like the design system root, except that `core/tokens.css` holds only
  # the new tokens and `components.md` only the new index lines: both are kept apart (proposed_tokens, index_text)
  # instead of replacing the real ones.
  class Overlay
    PROPOSED_TOKENS = "proposed/core/tokens.css"

    attr_reader :work, :files, :index_text
    attr_accessor :proposed_tokens

    def self.build(root, overlay_dir, cleanup: [])
      work = Dir.mktmpdir("css-linter-overlay")
      cleanup << work
      FileUtils.cp_r(File.join(root, "."), work)
      overlay = new(work)
      Dir.glob("**/*", base: overlay_dir).sort.each do |rel|
        full = File.join(overlay_dir, rel)
        next unless File.file?(full)
        next if rel.split("/").any? { |part| part.start_with?(".") }

        if rel == "core/tokens.css" then overlay.proposed_tokens = File.read(full)
        elsif rel == "components.md" then overlay.index_text = File.read(full)
        elsif rel.end_with?(".css")
          FileUtils.mkdir_p(File.dirname(File.join(work, rel)))
          FileUtils.cp(full, File.join(work, rel))
          overlay.files << rel
        end
      end
      overlay
    end

    def initialize(work)
      @work = work
      @files = []
      @index_text = ""
    end

    # The proposed tokens file as a source, or nil. It is kind :tokens and `proposed`, so it is not asked for every section.
    def proposed_tokens_source
      return unless proposed_tokens

      files << PROPOSED_TOKENS unless files.include?(PROPOSED_TOKENS)
      ProcessedSource.new(proposed_tokens, path: File.join(work, PROPOSED_TOKENS), rel: PROPOSED_TOKENS, kind: :tokens, proposed: true)
    end
  end
end
