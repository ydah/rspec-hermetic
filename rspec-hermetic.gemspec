# frozen_string_literal: true

require_relative "lib/rspec/hermetic/version"

Gem::Specification.new do |spec|
  spec.name = "rspec-hermetic"
  spec.version = RSpec::Hermetic::VERSION
  spec.authors = ["Yudai Takada"]
  spec.email = ["t.yudai92@gmail.com"]

  spec.summary = "Detect RSpec examples that leave shared state polluted."
  spec.description = "rspec-hermetic snapshots process state around each example and reports leaked global state or resources."
  spec.homepage = "https://github.com/ydah/rspec-hermetic"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir.chdir(__dir__) do
    Dir["lib/**/*.rb", "sig/**/*.rbs", "README.md", "LICENSE.txt"]
  end
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  spec.add_dependency "rspec-core", ">= 3.10", "< 4"
  spec.add_dependency "minitest", ">= 5", "< 7"
end
