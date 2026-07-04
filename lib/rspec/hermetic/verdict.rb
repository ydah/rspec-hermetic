# frozen_string_literal: true

module RSpec
  module Hermetic
    class Verdict
      Result = Struct.new(:pollutions, :warnings, :ignored, keyword_init: true) do
        def polluted?
          pollutions.any?
        end

        def reportable?
          polluted? || warnings.any?
        end
      end

      def initialize(configuration)
        @configuration = configuration
      end

      def call(change_set, example_allowances: [])
        pollutions = []
        warnings = []
        ignored = []

        change_set.changes.each do |change|
          if @configuration.allowlist.allowed?(change, example_allowances)
            ignored << change
          elsif @configuration.allowlist.append_only?(change) && change.append_only?
            warnings << change
          else
            pollutions << change
          end
        end

        Result.new(pollutions: pollutions, warnings: warnings, ignored: ignored)
      end
    end
  end
end
