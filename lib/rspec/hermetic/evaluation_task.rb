# frozen_string_literal: true

require "rake"

require_relative "corpus_evaluation"
require_relative "evaluation"

module RSpec
  module Hermetic
    class EvaluationTask
      extend ::Rake::DSL

      DEFAULT_OUTPUT = "tmp/rspec_hermetic_evaluation.json"

      def self.install(name = "hermetic:evaluate")
        namespace_name, short_name = name.to_s.split(":", 2)

        namespace namespace_name do
          desc "Run rspec-hermetic seeded pollution evaluation and write a JSON recall report"
          task short_name, [:output] do |_task, args|
            output = args[:output] || ENV["HERMETIC_EVALUATION_OUTPUT"] || DEFAULT_OUTPUT
            report = Evaluation.new(output_path: output).run
            seeded = report.fetch("seeded_pollution")
            puts "seeded recall #{seeded.fetch("detected")}/#{seeded.fetch("total")} (#{seeded.fetch("recall")})"
            puts "wrote #{output}"
          end
        end
      end

      def self.install_corpus(name = "hermetic:evaluate_corpus")
        namespace_name, short_name = name.to_s.split(":", 2)

        namespace namespace_name do
          desc "Run corpus evaluation using HERMETIC_COMMAND and optional HERMETIC_BASELINE_COMMAND"
          task short_name, [:output] do |_task, args|
            command = ENV.fetch("HERMETIC_COMMAND")
            output = args[:output] || ENV["HERMETIC_CORPUS_OUTPUT"] || "tmp/rspec_hermetic_corpus.json"
            report = CorpusEvaluation.new(
              output_path: output,
              project_path: ENV["HERMETIC_PROJECT"] || Dir.pwd,
              baseline_command: ENV["HERMETIC_BASELINE_COMMAND"],
              hermetic_command: command,
              candidate_report_path: ENV["HERMETIC_CANDIDATES"] || "tmp/rspec_hermetic_candidates.json",
              judgments_path: ENV["HERMETIC_JUDGMENTS"]
            ).run
            puts "corpus candidates #{report.fetch("candidate_count")}"
            puts "wrote #{output}"
          end
        end
      end
    end
  end
end
