# frozen_string_literal: true

require_relative "base"

module RSpec
  module Hermetic
    module Probe
      class Time < Base
        def capture(context)
          {}.tap do |values|
            capture_clock_offset(values)
            capture_active_support_time_helpers(values, context)
            capture_timecop(values)
          end
        end

        private

        def capture_clock_offset(values)
          wall_time = ::Time.now.to_f
          monotonic = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          values["clock.wall_monotonic_offset_seconds"] = (wall_time - monotonic).round
          values["Time.now.utc_offset"] = ::Time.now.utc_offset
        rescue StandardError => error
          values["clock.wall_monotonic_offset_seconds"] = "#{error.class}: #{error.message}"
        end

        def capture_active_support_time_helpers(values, context)
          return unless context

          simple_stubs = context.send(:simple_stubs) if context.respond_to?(:send)
          return unless simple_stubs&.respond_to?(:stubbed?)

          values["active_support.time_helpers.stubbed"] = simple_stubs.stubbed?
          values["active_support.time_helpers.stubbed_object_ids"] =
            simple_stubs.instance_variable_get(:@stubs)&.map { |stub| stub.object_id } if simple_stubs.instance_variable_defined?(:@stubs)
        rescue NameError, NoMethodError
          nil
        end

        def capture_timecop(values)
          return unless Object.const_defined?(:Timecop)

          timecop = Object.const_get(:Timecop)
          values["Timecop.frozen?"] = timecop.frozen? if timecop.respond_to?(:frozen?)
          values["Timecop.travelled?"] = timecop.travelled? if timecop.respond_to?(:travelled?)
          values["Timecop.stack"] = timecop.top_stack_item.inspect if timecop.respond_to?(:top_stack_item)
        rescue StandardError => error
          values["Timecop"] = "#{error.class}: #{error.message}"
        end
      end
    end
  end
end
