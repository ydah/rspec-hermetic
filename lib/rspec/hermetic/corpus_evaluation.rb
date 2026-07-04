# frozen_string_literal: true

require "json"
require "fileutils"
require "open3"
require "time"

require_relative "candidate_report"

module RSpec
  module Hermetic
    class CorpusEvaluation
      def initialize(
        output_path:,
        project_path: Dir.pwd,
        baseline_command: nil,
        hermetic_command:,
        candidate_report_path: "tmp/rspec_hermetic_candidates.json",
        judgments_path: nil
      )
        @output_path = output_path
        @project_path = project_path
        @baseline_command = baseline_command
        @hermetic_command = hermetic_command
        @candidate_report_path = candidate_report_path
        @judgments_path = judgments_path
      end

      def run
        baseline = run_command(@baseline_command) if @baseline_command
        hermetic = run_command(@hermetic_command)
        candidates = read_candidates
        report = {
          "project_path" => @project_path,
          "generated_at" => Time.now.utc.iso8601,
          "baseline" => baseline,
          "hermetic" => hermetic,
          "overhead" => overhead(baseline, hermetic),
          "candidates" => candidates,
          "candidate_count" => candidates.length,
          "false_alarm" => false_alarm_summary(candidates)
        }.compact
        write(report)
        report
      end

      private

      def run_command(command)
        started_at = monotonic_now
        stdout, stderr, status = Open3.capture3(command, chdir: @project_path)
        {
          "command" => command,
          "status" => status.exitstatus,
          "success" => status.success?,
          "duration_seconds" => monotonic_now - started_at,
          "stdout_tail" => tail(stdout),
          "stderr_tail" => tail(stderr)
        }
      end

      def read_candidates
        path = File.expand_path(@candidate_report_path, @project_path)
        return [] unless File.exist?(path)

        CandidateReport.new(path).read
      end

      def false_alarm_summary(candidates)
        judgments = read_judgments
        return { "judged" => 0, "false_alarms" => nil, "rate" => nil } if judgments.empty?

        judged = candidates.filter_map { |candidate| judgment_for(judgments, candidate) }
        false_alarms = judged.count { |judgment| judgment == "false_alarm" }
        {
          "judged" => judged.length,
          "false_alarms" => false_alarms,
          "rate" => judged.empty? ? nil : false_alarms.fdiv(judged.length)
        }
      end

      def read_judgments
        return {} unless @judgments_path && File.exist?(@judgments_path)

        JSON.parse(File.read(@judgments_path))
      rescue JSON::ParserError
        {}
      end

      def judgment_for(judgments, candidate)
        judgments[candidate_key(candidate)] ||
          judgments[[candidate["polluter"], candidate["victim"], candidate["probe"], candidate["key"]].join("|")]
      end

      def candidate_key(candidate)
        candidate.fetch("id") do
          [candidate["polluter"], candidate["victim"], candidate["probe"], candidate["key"]].join("|")
        end
      end

      def overhead(baseline, hermetic)
        return nil unless baseline && hermetic && baseline["duration_seconds"].positive?

        {
          "seconds" => hermetic["duration_seconds"] - baseline["duration_seconds"],
          "ratio" => hermetic["duration_seconds"].fdiv(baseline["duration_seconds"])
        }
      end

      def write(report)
        FileUtils.mkdir_p(File.dirname(@output_path))
        File.write(@output_path, "#{JSON.pretty_generate(report)}\n")
      end

      def tail(text)
        text.lines.last(50).join
      end

      def monotonic_now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
