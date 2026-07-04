# frozen_string_literal: true

require "json"
require "fileutils"

module RSpec
  module Hermetic
    class CandidateReport
      def initialize(path)
        @path = path
      end

      def append(candidate)
        candidates = read
        candidates << candidate
        write(candidates)
      end

      def read
        return [] unless @path && File.exist?(@path)

        content = File.read(@path)
        return [] if content.strip.empty?

        parsed = JSON.parse(content)
        parsed.is_a?(Array) ? parsed : [parsed]
      rescue JSON::ParserError
        read_json_lines
      end

      private

      def read_json_lines
        File.readlines(@path, chomp: true).filter_map do |line|
          next if line.strip.empty?

          JSON.parse(line)
        end
      end

      def write(candidates)
        FileUtils.mkdir_p(File.dirname(@path))
        File.write(@path, "#{JSON.pretty_generate(candidates)}\n")
      end
    end
  end
end
