# frozen_string_literal: true

module RSpec
  module Hermetic
    module Probe
      class Base
        def initialize(configuration)
          @configuration = configuration
        end

        def name
          self.class.name.split("::").last.gsub(/([a-z])([A-Z])/, "\\1_\\2").downcase.to_sym
        end
      end
    end
  end
end
