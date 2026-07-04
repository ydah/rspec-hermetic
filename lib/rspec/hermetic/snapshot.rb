# frozen_string_literal: true

module RSpec
  module Hermetic
    class Snapshot
      attr_reader :data, :errors, :timings

      def initialize(data:, errors: {}, timings: {})
        @data = data
        @errors = errors
        @timings = timings
      end

      def self.capture(probes, context: nil)
        data = {}
        errors = {}
        timings = {}

        probes.each do |probe|
          started_at = monotonic_now
          data[probe.name] = probe.capture(context)
        rescue StandardError => error
          errors[probe.name] = "#{error.class}: #{error.message}"
          data[probe.name] = {}
        ensure
          timings[probe.name] = monotonic_now - started_at if started_at
        end

        new(data: data, errors: errors, timings: timings)
      end

      def self.monotonic_now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
