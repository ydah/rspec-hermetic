# frozen_string_literal: true

module RSpec
  module Hermetic
    MISSING_VALUE = Object.new.freeze

    Change = Struct.new(:probe, :key, :before, :after, keyword_init: true) do
      def addition?
        before.equal?(self.class::MISSING) && !after.equal?(self.class::MISSING)
      end

      def removal?
        after.equal?(self.class::MISSING) && !before.equal?(self.class::MISSING)
      end

      def mutation?
        !addition? && !removal?
      end

      def token_candidates
        [
          probe.to_sym,
          key.to_s.tr(".[]\"$/:-", "_").gsub(/__+/, "_").downcase.to_sym,
          "#{probe}:#{key}".to_sym
        ]
      end

      def append_only?
        return true if addition?
        return false if removal?

        append_only_value?(before, after)
      end

      private

      def append_only_value?(before_value, after_value)
        if wrapped_value?(before_value) && wrapped_value?(after_value)
          return append_only_value?(before_value[:value], after_value[:value])
        end

        if before_value.is_a?(String) && after_value.is_a?(String)
          after_value.start_with?(before_value)
        elsif before_value.is_a?(Array) && after_value.is_a?(Array)
          after_value.length >= before_value.length && after_value.first(before_value.length) == before_value
        elsif before_value.is_a?(Hash) && after_value.is_a?(Hash)
          (before_value.keys - after_value.keys).empty? &&
            before_value.all? { |key, value| after_value[key] == value }
        else
          false
        end
      end

      def wrapped_value?(value)
        value.is_a?(Hash) && value.key?(:value) && value.key?(:reachable_graph)
      end
    end

    Change.const_set(:MISSING, MISSING_VALUE)
  end
end
