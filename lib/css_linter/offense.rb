# frozen_string_literal: true

module CSSLinter
  # One finding. Carries what the Agent formatter and the cops' tests read; `to_rubocop` builds the real thing for
  # RuboCop's own formatters (the only users of RuboCop at run time, loaded on demand).
  class Offense
    attr_reader :severity, :location, :message, :cop_name, :status, :corrector

    def initialize(severity, location, message, cop_name, status = :unsupported, corrector = nil)
      @severity = severity
      @location = location
      @message = message
      @cop_name = cop_name
      @status = status
      @corrector = corrector
    end

    def line = location.line
    def column = location.column
    def real_column = location.column + 1
    def correctable? = status == :correctable
    def corrected? = status == :corrected
    def source_line = location.source_line

    def to_rubocop
      require "rubocop"
      RuboCop::Cop::Offense.new(severity, location, message, cop_name, status, corrector)
    end
  end
end
