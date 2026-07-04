# frozen_string_literal: true

require_relative "../stable_value"
require_relative "base"

module RSpec
  module Hermetic
    module Probe
      class Globals < Base
        WATCHED_GLOBALS = %i[
          $LOAD_PATH
          $LOADED_FEATURES
          $PROGRAM_NAME
          $VERBOSE
          $DEBUG
          $stdin
          $stdout
          $stderr
        ].freeze

        def capture(_context)
          WATCHED_GLOBALS.each_with_object({}) do |name, values|
            values[name.to_s] = StableValue.capture(eval(name.to_s, TOPLEVEL_BINDING))
          rescue StandardError => error
            values[name.to_s] = "#{error.class}: #{error.message}"
          end
        end
      end
    end
  end
end
