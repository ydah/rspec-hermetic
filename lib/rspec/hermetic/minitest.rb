# frozen_string_literal: true

begin
  gem "minitest"
rescue Gem::LoadError
  nil
end

require "minitest"

require_relative "../hermetic"

module RSpec
  module Hermetic
    module Minitest
      class Example
        attr_reader :metadata, :full_description, :location, :exception

        def initialize(test, block)
          @test = test
          @block = block
          @metadata = {}
          @full_description = "#{test.class}##{test.name}"
          @location = source_location(test)
        end

        def run
          result = @block.call
          @exception = result.failures.first if result.respond_to?(:failures) && result.failures.any?
          result
        rescue StandardError => error
          @exception = error
          raise
        end

        def reporter
          nil
        end

        private

        def source_location(test)
          location = test.method(test.name).source_location
          location ? location.join(":") : full_description
        rescue NameError
          full_description
        end
      end

      module TestMethods
        def run
          result = nil
          example = Example.new(self, proc { result = super() })
          RSpec::Hermetic.minitest_runner.call(example, self)
          result
        end
      end

      def self.install!
        return if @installed

        ::Minitest::Test.prepend(TestMethods)
        @installed = true
      end
    end

    class << self
      attr_reader :minitest_runner

      def configure_minitest
        yield configuration if block_given?
        @minitest_runner = Runner.new(configuration)
        Minitest.install!
        configuration
      end
    end
  end
end

RSpec::Hermetic.configure_minitest unless ENV["RSPEC_HERMETIC_MINITEST_AUTO_INSTALL"] == "false"
