# frozen_string_literal: true

module CSSLinter
  # Every Cop subclass, by name. Our own: RuboCop's registry is not used (spike S-A, S-B).
  module Registry
    @cops = {}

    class << self
      def register(klass)
        return if klass.name.nil? || !klass.name.start_with?("CSSLinter::Cops::")
        @cops[klass.cop_name] = klass
      end

      def unregister(name) = @cops.delete(name) # for tests that define a throwaway cop
      def all = @cops.values
      def [](name) = @cops[name]
      def names = @cops.keys.sort
      def known?(name) = @cops.key?(name)
    end
  end
end
