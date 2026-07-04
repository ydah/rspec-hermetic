# frozen_string_literal: true

require_relative "../stable_value"
require_relative "base"

module RSpec
  module Hermetic
    module Probe
      class Randomness < Base
        def capture(_context)
          {}.tap do |values|
            capture_default_random(values)
            capture_srand_seed(values) if @configuration.randomness_seed_probe
            capture_factory_bot_sequences(values)
          end
        end

        private

        def capture_default_random(values)
          values["Random.seed"] = ::Random.seed if ::Random.respond_to?(:seed)
          return unless ::Random.const_defined?(:DEFAULT)

          values["Random::DEFAULT"] = StableValue.capture(::Random.const_get(:DEFAULT))
        rescue StandardError => error
          values["Random::DEFAULT"] = "#{error.class}: #{error.message}"
        end

        def capture_srand_seed(values)
          previous_seed = Kernel.srand
          Kernel.srand(previous_seed)
          values["Kernel.srand.seed"] = previous_seed
        end

        def capture_factory_bot_sequences(values)
          return unless defined?(::FactoryBot)

          sequences = factory_bot_sequences
          return unless sequences

          values["FactoryBot.sequences"] = StableValue.capture(sequences)
          values["FactoryBot.sequence_counters"] = factory_bot_sequence_counters(sequences)
        rescue StandardError => error
          values["FactoryBot.sequences"] = "#{error.class}: #{error.message}"
        end

        def factory_bot_sequences
          return ::FactoryBot.sequences if ::FactoryBot.respond_to?(:sequences)
          if defined?(::FactoryBot::Internal) && ::FactoryBot::Internal.respond_to?(:sequences)
            return ::FactoryBot::Internal.sequences
          end

          nil
        end

        def factory_bot_sequence_counters(sequences)
          Array(sequences).each_with_object({}) do |sequence, counters|
            name = if sequence.respond_to?(:name)
                     sequence.name
                   else
                     sequence.object_id
                   end
            counters[name.to_s] = sequence_counter(sequence)
          end
        end

        def sequence_counter(sequence)
          return sequence.value if sequence.respond_to?(:value)

          %i[@value @counter @sequence].each do |ivar|
            return StableValue.capture(sequence.instance_variable_get(ivar)) if sequence.instance_variable_defined?(ivar)
          end
          StableValue.capture(sequence)
        end
      end
    end
  end
end
