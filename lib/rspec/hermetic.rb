# frozen_string_literal: true

require_relative "hermetic/version"
require_relative "hermetic/configuration"
require_relative "hermetic/runner"

module RSpec
  module Hermetic
    class Error < StandardError; end

    class << self
      attr_reader :runner

      def configuration
        @configuration ||= Configuration.new
      end

      def configure(rspec_config = nil)
        yield configuration if block_given?
        install!(rspec_config) if rspec_config
        configuration
      end

      def install!(rspec_config)
        @installed_config_ids ||= {}
        return if @installed_config_ids[rspec_config.object_id]

        @runner = Runner.new(configuration)
        hook = proc { |example| ::RSpec::Hermetic.runner.call(example, self) }

        if rspec_config.respond_to?(:hooks) && rspec_config.hooks.respond_to?(:register)
          install_outer_around_hook(rspec_config, hook)
        elsif rspec_config.respond_to?(:prepend_around)
          rspec_config.prepend_around(:each, &hook)
        else
          rspec_config.around(:each, &hook)
        end

        @installed_config_ids[rspec_config.object_id] = true
      end

      private

      def install_outer_around_hook(rspec_config, hook)
        hook.__id__
        if rspec_config.respond_to?(:add_hook_to_existing_matching_groups, true)
          rspec_config.send(:add_hook_to_existing_matching_groups, [], :each) do |group|
            group.hooks.register(:append, :around, :each, &hook)
          end
        end
        rspec_config.hooks.register(:append, :around, :each, &hook)
      end
    end
  end
end

module Rspec
  Hermetic = ::RSpec::Hermetic unless const_defined?(:Hermetic, false)
end
