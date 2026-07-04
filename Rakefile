# frozen_string_literal: true

require "bundler/gem_tasks"
require "rspec/core/rake_task"
require "rspec/hermetic/evaluation_task"
require "rspec/hermetic/verify_task"

RSpec::Core::RakeTask.new(:spec)
RSpec::Hermetic::EvaluationTask.install
RSpec::Hermetic::EvaluationTask.install_corpus
RSpec::Hermetic::VerifyTask.install

task default: :spec
