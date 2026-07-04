# frozen_string_literal: true

require "json"
require "fileutils"
require "tmpdir"
require "time"

require_relative "../hermetic"

module RSpec
  module Hermetic
    class Evaluation
      Example = Struct.new(:metadata, :full_description, :location, :block, keyword_init: true) do
        attr_reader :exception

        def run
          block.call
        rescue StandardError => error
          @exception = error
          raise
        end

        def reporter
          self
        end

        def message(_text); end
      end

      def initialize(output_path: "tmp/rspec_hermetic_evaluation.json")
        @output_path = output_path
      end

      def run
        report = {
          "seeded_pollution" => seeded_pollution_results,
          "generated_at" => Time.now.utc.iso8601
        }
        write(report)
        report
      end

      private

      def seeded_pollution_results
        cases = [
          seeded_case(:env) { ENV["RSPEC_HERMETIC_EVAL"] = "dirty" },
          seeded_case(
            :constants,
            setup: method(:setup_constant_case),
            cleanup: method(:cleanup_constant_case),
            configure: proc { |config| config.constant_namespaces = [HermeticEvaluationState] }
          ) do
            HermeticEvaluationState::STORE << :dirty
          end,
          seeded_case(:globals, cleanup: method(:cleanup_global_case)) { $LOAD_PATH << "/tmp/rspec-hermetic-eval" },
          seeded_case(:ruby_runtime, cleanup: method(:cleanup_ruby_runtime_case)) do
            Thread.abort_on_exception = !Thread.abort_on_exception
          end,
          seeded_case(:rails, setup: method(:setup_rails_case), cleanup: method(:cleanup_rails_case)) do
            I18n.locale = :ja
          end,
          seeded_case(:time, cleanup: method(:cleanup_time_case)) { setup_time_case },
          seeded_case(:randomness, configure: proc { |config| config.randomness_seed_probe = true }) { Kernel.srand(12_345) },
          seeded_case(:resources, cleanup: method(:cleanup_resource_case)) do
            @evaluation_thread = Thread.new { sleep 5 }
            sleep 0.05
          end,
          seeded_filesystem_case
        ]

        total = cases.length
        detected = cases.count { |result| result["detected"] }
        {
          "total" => total,
          "detected" => detected,
          "recall" => total.zero? ? 0.0 : detected.fdiv(total),
          "cases" => cases
        }
      end

      def seeded_case(probe, setup: nil, cleanup: nil, configure: nil, &block)
        setup&.call
        config = Configuration.new
        config.probes = [probe]
        config.on_pollution = :report
        configure&.call(config)
        runner = Runner.new(config)
        example = Example.new(
          metadata: {},
          full_description: "seeded #{probe} pollution",
          location: "evaluation/#{probe}",
          block: block
        )
        runner.call(example, nil)
        result_for(probe, runner)
      ensure
        cleanup&.call
        ENV.delete("RSPEC_HERMETIC_EVAL") if probe == :env
      end

      def seeded_filesystem_case
        Dir.mktmpdir do |dir|
          seeded_case(
            :filesystem,
            configure: proc do |config|
              config.root_path = dir
              config.filesystem_paths = ["."]
            end
          ) { File.write(File.join(dir, "dirty.txt"), "dirty") }
        end
      end

      def result_for(probe, runner)
        pollutions = runner.records.sum { |record| record[:verdict].pollutions.count }
        warnings = runner.records.sum { |record| record[:verdict].warnings.count }
        {
          "probe" => probe.to_s,
          "detected" => pollutions.positive? || warnings.positive?,
          "pollutions" => pollutions,
          "warnings" => warnings
        }
      end

      def setup_constant_case
        Object.const_set(:HermeticEvaluationState, Module.new)
        HermeticEvaluationState.const_set(:STORE, [])
      end

      def cleanup_constant_case
        Object.__send__(:remove_const, :HermeticEvaluationState) if Object.const_defined?(:HermeticEvaluationState)
      end

      def cleanup_global_case
        $LOAD_PATH.delete("/tmp/rspec-hermetic-eval")
      end

      def cleanup_ruby_runtime_case
        Thread.abort_on_exception = false
      end

      def setup_rails_case
        @previous_i18n = Object.const_get(:I18n) if Object.const_defined?(:I18n)
        Object.__send__(:remove_const, :I18n) if Object.const_defined?(:I18n)
        i18n = Class.new do
          class << self
            attr_accessor :locale, :default_locale
          end
        end
        i18n.locale = :en
        i18n.default_locale = :en
        Object.const_set(:I18n, i18n)
      end

      def cleanup_rails_case
        Object.__send__(:remove_const, :I18n) if Object.const_defined?(:I18n)
        Object.const_set(:I18n, @previous_i18n) if @previous_i18n
        @previous_i18n = nil
      end

      def setup_time_case
        @previous_time_now = Time.method(:now)
        previous = @previous_time_now
        Time.define_singleton_method(:now) { previous.call + 3600 }
      end

      def cleanup_time_case
        Time.define_singleton_method(:now, @previous_time_now) if @previous_time_now
        @previous_time_now = nil
      end

      def cleanup_resource_case
        @evaluation_thread&.kill
        @evaluation_thread&.join
        @evaluation_thread = nil
      end

      def write(report)
        FileUtils.mkdir_p(File.dirname(@output_path))
        File.write(@output_path, "#{JSON.pretty_generate(report)}\n")
      end
    end
  end
end
