# frozen_string_literal: true

require_relative "change"

module RSpec
  module Hermetic
    class ChangeSet
      attr_reader :changes, :before_errors, :after_errors, :before_timings, :after_timings

      def initialize(changes:, before_errors:, after_errors:, before_timings:, after_timings:)
        @changes = changes
        @before_errors = before_errors
        @after_errors = after_errors
        @before_timings = before_timings
        @after_timings = after_timings
      end

      def empty?
        changes.empty?
      end

      def errors?
        before_errors.any? || after_errors.any?
      end

      def timings
        probe_names = before_timings.keys | after_timings.keys
        probe_names.to_h do |probe|
          [probe, before_timings.fetch(probe, 0.0) + after_timings.fetch(probe, 0.0)]
        end
      end
    end

    class Diff
      def self.between(before_snapshot, after_snapshot)
        changes = []
        probe_names = before_snapshot.data.keys | after_snapshot.data.keys

        probe_names.each do |probe|
          before_data = before_snapshot.data.fetch(probe, {})
          after_data = after_snapshot.data.fetch(probe, {})
          keys = before_data.keys | after_data.keys

          keys.each do |key|
            before_value = before_data.key?(key) ? before_data[key] : Change::MISSING
            after_value = after_data.key?(key) ? after_data[key] : Change::MISSING
            next if before_value == after_value

            changes << Change.new(probe: probe, key: key, before: before_value, after: after_value)
          end
        end

        ChangeSet.new(
          changes: changes,
          before_errors: before_snapshot.errors,
          after_errors: after_snapshot.errors,
          before_timings: before_snapshot.timings,
          after_timings: after_snapshot.timings
        )
      end
    end
  end
end
