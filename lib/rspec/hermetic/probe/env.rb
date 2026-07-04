# frozen_string_literal: true

require_relative "base"

module RSpec
  module Hermetic
    module Probe
      class Env < Base
        def capture(_context)
          ENV.to_h
        end
      end
    end
  end
end
