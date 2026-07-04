# frozen_string_literal: true

require_relative "diff"
require_relative "candidate_report"
require_relative "formatter"
require_relative "probe"
require_relative "resource_tracker"
require_relative "restorer"
require_relative "snapshot"
require_relative "verdict"

module RSpec
  module Hermetic
    class Runner
      attr_reader :records

      def initialize(configuration)
        @configuration = configuration
        @records = []
        @suite_baseline = nil
        @last_writers = {}
        @example_count = 0
      end

      def call(example, context)
        @example_count += 1
        probes = build_probes
        before = Snapshot.capture(probes, context: context)
        @suite_baseline ||= before

        ResourceTracker.start! if @configuration.track_resource_origins
        example.run
      ensure
        if before
          after = Snapshot.capture(probes, context: context)
          ResourceTracker.stop! if @configuration.track_resource_origins
          change_set = Diff.between(before, after)
          result = Verdict.new(@configuration).call(
            change_set,
            example_allowances: example_allowances(example)
          )
          record(example, change_set, result)
          report_pollution(example, change_set, result)
          report_probe_errors(example, change_set, result)
          report_forensic_victim(example, before) if @configuration.forensic && failed?(example)
          remember_writers(example, change_set)
          restore_state(change_set, before, context)
          fail_example!(example, result, change_set) if should_fail_for_pollution?(example, result)
        end
      end

      private

      def build_probes
        Array(@configuration.probes).filter_map do |name|
          next unless sampled?(name)

          Probe.build(name, @configuration)
        end
      end

      def sampled?(name)
        return true if @example_count == 1

        (@example_count % @configuration.probe_interval(name)).zero?
      end

      def example_allowances(example)
        metadata = example.respond_to?(:metadata) ? example.metadata : {}
        hermetic = metadata[:hermetic]
        hermetic.is_a?(Hash) ? hermetic[:allow] : nil
      end

      def record(example, change_set, result)
        return unless result.reportable? || change_set.after_errors.any?

        @records << {
          example: example,
          changes: change_set,
          verdict: result
        }
      end

      def report_pollution(example, change_set, result)
        return unless result.reportable?
        return if @configuration.on_pollution == :fail

        message = Formatter.pollution_message(example, result, change_set)
        reporter_message(example, message)
      end

      def report_probe_errors(example, change_set, result)
        return unless @configuration.report_probe_errors
        return if result.reportable?
        return unless change_set.errors?

        reporter_message(example, Formatter.probe_error_message(example, change_set))
      end

      def report_forensic_victim(example, before_snapshot)
        dirty = Diff.between(@suite_baseline, before_snapshot).changes
        return if dirty.empty?

        reporter_message(example, Formatter.forensic_message(example, dirty, @last_writers))
        write_candidates(example, dirty)
      end

      def remember_writers(example, change_set)
        change_set.changes.each do |change|
          @last_writers[[change.probe, change.key]] = example_label(example)
        end
      end

      def fail_example!(example, result, change_set)
        message = Formatter.pollution_message(example, result, change_set)
        raise Error, message
      end

      def should_fail_for_pollution?(example, result)
        result.polluted? && @configuration.on_pollution == :fail && !failed?(example)
      end

      def restore_state(change_set, before_snapshot, context)
        return unless @configuration.auto_reset

        Restorer.new(@configuration).restore(change_set, before_snapshot, context: context)
      end

      def write_candidates(example, changes)
        return unless @configuration.candidate_report_path

        report = CandidateReport.new(File.join(@configuration.root_path, @configuration.candidate_report_path))
        changes.each do |change|
          polluter = @last_writers[[change.probe, change.key]]
          next unless polluter

          report.append(
            "polluter" => polluter,
            "victim" => example_label(example),
            "probe" => change.probe,
            "key" => change.key,
            "before" => safe_json(change.before),
            "after" => safe_json(change.after)
          )
        end
      rescue StandardError => error
        reporter_message(example, "HERMETIC CANDIDATE REPORT ERROR #{error.class}: #{error.message}")
      end

      def reporter_message(example, message)
        reporter = if example.respond_to?(:reporter)
                     example.reporter
                   elsif defined?(::RSpec) && ::RSpec.respond_to?(:configuration)
                     ::RSpec.configuration.reporter
                   end

        if reporter&.respond_to?(:message)
          reporter.message(message)
        else
          warn(message)
        end
      end

      def failed?(example)
        example.respond_to?(:exception) && !example.exception.nil?
      end

      def example_label(example)
        return example.location if example.respond_to?(:location) && example.location

        example.respond_to?(:full_description) ? example.full_description : example.object_id.to_s
      end

      def safe_json(value)
        return nil if value.equal?(Change::MISSING)

        JSON.parse(JSON.generate(value))
      rescue StandardError
        value.inspect
      end
    end
  end
end
