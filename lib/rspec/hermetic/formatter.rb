# frozen_string_literal: true

require_relative "change"

module RSpec
  module Hermetic
    class Formatter
      def self.pollution_message(example, result, change_set)
        new.pollution_message(example, result, change_set)
      end

      def self.forensic_message(example, changes, last_writers)
        new.forensic_message(example, changes, last_writers)
      end

      def self.probe_error_message(example, change_set)
        new.probe_error_message(example, change_set)
      end

      def pollution_message(example, result, change_set)
        lines = ["POLLUTER  #{example_location(example)}"]
        result.pollutions.each { |change| lines << "  #{format_change(change)}" }
        result.warnings.each { |change| lines << "  #{format_change(change)}  (append-only warning)" }
        append_probe_errors(lines, change_set)
        append_timings(lines, change_set)
        lines << "  hint: this example left shared state changed for later examples"
        lines.join("\n")
      end

      def forensic_message(example, changes, last_writers)
        lines = ["VICTIM    #{example_location(example)} started with dirty shared state"]
        changes.each do |change|
          writer = last_writers[[change.probe, change.key]]
          suffix = writer ? "  (last changed by #{writer})" : ""
          lines << "  #{format_change(change)}#{suffix}"
        end
        lines.join("\n")
      end

      def probe_error_message(example, change_set)
        lines = ["HERMETIC PROBE ERROR  #{example_location(example)}"]
        append_probe_errors(lines, change_set)
        append_timings(lines, change_set)
        lines.join("\n")
      end

      private

      def example_location(example)
        location = example.respond_to?(:location) ? example.location : nil
        description = example.respond_to?(:full_description) ? example.full_description : nil
        [location, description].compact.join(" ")
      end

      def format_change(change)
        "#{display_key(change)} #{display_value(change.before)} -> #{display_value(change.after)} (probe: #{change.probe})"
      end

      def display_key(change)
        case change.probe
        when :env
          "ENV[#{change.key.inspect}]"
        else
          change.key.to_s
        end.ljust(28)
      end

      def display_value(value)
        return "<missing>" if value.equal?(Change::MISSING)

        value.inspect
      end

      def append_probe_errors(lines, change_set)
        change_set.before_errors.each do |probe, error|
          lines << "  before probe error #{probe}: #{error}"
        end
        change_set.after_errors.each do |probe, error|
          lines << "  after probe error #{probe}: #{error}"
        end
      end

      def append_timings(lines, change_set)
        return if change_set.timings.empty?

        timing = change_set.timings.map do |probe, seconds|
          "#{probe}=#{(seconds * 1000).round(2)}ms"
        end.join(", ")
        lines << "  probe timings: #{timing}"
      end
    end
  end
end
