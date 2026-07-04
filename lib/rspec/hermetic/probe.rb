# frozen_string_literal: true

require_relative "probe/env"
require_relative "probe/constants"
require_relative "probe/globals"
require_relative "probe/ruby_runtime"
require_relative "probe/rails"
require_relative "probe/time"
require_relative "probe/randomness"
require_relative "probe/resources"
require_relative "probe/filesystem"

module RSpec
  module Hermetic
    module Probe
      REGISTRY = {
        env: Env,
        constants: Constants,
        globals: Globals,
        ruby_runtime: RubyRuntime,
        rails: Rails,
        time: Time,
        randomness: Randomness,
        resources: Resources,
        filesystem: Filesystem
      }.freeze

      module_function

      def build(name, configuration)
        probe_class = REGISTRY.fetch(name.to_sym) do
          raise Error, "unknown hermetic probe: #{name.inspect}"
        end
        probe_class.new(configuration)
      end
    end
  end
end
