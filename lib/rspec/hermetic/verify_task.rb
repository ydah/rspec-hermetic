# frozen_string_literal: true

require "json"
require "rake"

require_relative "../hermetic"
require_relative "candidate_report"

module RSpec
  module Hermetic
    class VerifyTask
      extend ::Rake::DSL

      DEFAULT_CANDIDATES = "tmp/rspec_hermetic_candidates.json"

      def self.install(name = "hermetic:verify")
        task_name = name.to_s
        namespace_name, short_name = task_name.split(":", 2)

        namespace namespace_name do
          desc "Verify rspec-hermetic polluter/victim candidates by running victim alone and polluter before victim"
          task short_name, [:candidates] do |_task, args|
            new(args[:candidates] || ENV["HERMETIC_CANDIDATES"] || DEFAULT_CANDIDATES).run
          end
        end
      end

      def initialize(candidates_path, output: $stdout)
        @candidates_path = candidates_path
        @output = output
      end

      def run
        candidates.each do |candidate|
          polluter = candidate.fetch("polluter")
          victim = candidate.fetch("victim")
          verify_pair(polluter, victim)
        end
      end

      private

      def candidates
        raise Errno::ENOENT, @candidates_path unless File.exist?(@candidates_path)

        CandidateReport.new(@candidates_path).read
      rescue Errno::ENOENT
        raise Error, "candidate file not found: #{@candidates_path}"
      rescue JSON::ParserError => error
        raise Error, "invalid candidate JSON #{@candidates_path}: #{error.message}"
      end

      def verify_pair(polluter, victim)
        victim_status = run_rspec([victim])
        pair_status = run_rspec([polluter, victim])
        manifest = victim_status && !pair_status
        @output.puts "#{manifest ? "MANIFEST" : "unconfirmed"} #{polluter} -> #{victim}"
      end

      def run_rspec(locations)
        system("bundle", "exec", "rspec", "--order", "defined", *locations)
      end
    end
  end
end
