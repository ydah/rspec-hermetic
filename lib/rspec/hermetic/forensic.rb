# frozen_string_literal: true

require_relative "../hermetic"

module RSpec
  module Hermetic
    module Forensic
      def self.install!(rspec_config)
        Hermetic.configure(rspec_config) do |configuration|
          configuration.forensic = true
          configuration.on_pollution = :report if configuration.on_pollution == :risky
        end
      end
    end
  end
end

if defined?(::RSpec) && ::RSpec.respond_to?(:configure)
  ::RSpec.configure do |config|
    ::RSpec::Hermetic::Forensic.install!(config)
  end
end
