# frozen_string_literal: true

module RSpec
  module Hermetic
    VERSION = "0.1.0"
  end
end

module Rspec
  Hermetic = ::RSpec::Hermetic unless const_defined?(:Hermetic, false)
end
