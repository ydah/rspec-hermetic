# frozen_string_literal: true

require_relative "base"

module RSpec
  module Hermetic
    module Probe
      class RubyRuntime < Base
        WARNING_CATEGORIES = %i[deprecated experimental performance].freeze

        def capture(_context)
          {
            "$VERBOSE" => $VERBOSE,
            "$DEBUG" => $DEBUG,
            "Encoding.default_external" => Encoding.default_external&.name,
            "Encoding.default_internal" => Encoding.default_internal&.name,
            "Thread.abort_on_exception" => Thread.abort_on_exception,
            "Thread.report_on_exception" => Thread.report_on_exception,
            "GC.stress" => GC.stress
          }.merge(warning_settings)
        end

        private

        def warning_settings
          return {} unless defined?(Warning)

          WARNING_CATEGORIES.each_with_object({}) do |category, values|
            values["Warning[:#{category}]"] = Warning[category]
          rescue ArgumentError
            values["Warning[:#{category}]"] = :unsupported
          end
        end
      end
    end
  end
end
