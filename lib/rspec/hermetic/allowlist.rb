# frozen_string_literal: true

require "fileutils"

module RSpec
  module Hermetic
    class Allowlist
      attr_reader :env_patterns, :path_patterns, :constant_patterns, :append_only_patterns

      def initialize
        @env_patterns = []
        @path_patterns = []
        @constant_patterns = []
        @append_only_patterns = []
      end

      def env(*patterns)
        @env_patterns.concat(patterns)
      end

      def path(*patterns)
        @path_patterns.concat(patterns)
      end

      def constant(*patterns)
        @constant_patterns.concat(patterns)
      end

      def append_only(*patterns)
        @append_only_patterns.concat(patterns)
      end

      def allowed?(change, example_allowances)
        allowed_by_metadata?(change, example_allowances) ||
          allowed_env?(change) ||
          allowed_path?(change) ||
          allowed_constant?(change)
      end

      def append_only?(change)
        pattern_match?(append_only_patterns, change.key.to_s)
      end

      private

      def allowed_by_metadata?(change, example_allowances)
        allowances = Array(example_allowances).map(&:to_sym)
        (change.token_candidates & allowances).any?
      end

      def allowed_env?(change)
        change.probe == :env && pattern_match?(env_patterns, change.key.to_s)
      end

      def allowed_path?(change)
        change.probe == :filesystem && pattern_match?(path_patterns, change.key.to_s)
      end

      def allowed_constant?(change)
        change.probe == :constants && pattern_match?(constant_patterns, change.key.to_s)
      end

      def pattern_match?(patterns, value)
        patterns.any? do |pattern|
          case pattern
          when Regexp
            pattern.match?(value)
          else
            File.fnmatch?(pattern.to_s, value, File::FNM_PATHNAME | File::FNM_EXTGLOB)
          end
        end
      end
    end
  end
end
