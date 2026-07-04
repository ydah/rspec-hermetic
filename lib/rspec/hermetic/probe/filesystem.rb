# frozen_string_literal: true

require "digest"
require "find"
require "pathname"

require_relative "base"

module RSpec
  module Hermetic
    module Probe
      class Filesystem < Base
        def capture(_context)
          roots.each_with_object({}) do |root, values|
            scan_root(Pathname(root), values)
          end
        end

        private

        def roots
          Array(@configuration.filesystem_paths).map do |path|
            Pathname(path).absolute? ? path : File.join(@configuration.root_path, path)
          end
        end

        def scan_root(root, values)
          return unless root.exist?

          count = 0
          Find.find(root.to_s) do |path|
            pathname = Pathname(path)
            if excluded?(pathname)
              Find.prune if pathname.directory?
              next
            end

            rel = pathname.relative_path_from(Pathname(@configuration.root_path)).to_s
            if too_deep?(rel)
              Find.prune if pathname.directory?
              next
            end

            values[rel] = file_entry(pathname)
            count += 1
            raise Error, "filesystem probe exceeded #{@configuration.filesystem_max_entries} entries" if count > @configuration.filesystem_max_entries
          end
        end

        def excluded?(pathname)
          rel = pathname.relative_path_from(Pathname(@configuration.root_path)).to_s
          @configuration.filesystem_exclude_patterns.any? do |pattern|
            File.fnmatch?(pattern.to_s, rel, File::FNM_PATHNAME | File::FNM_EXTGLOB)
          end
        rescue ArgumentError
          false
        end

        def too_deep?(relative_path)
          return false unless @configuration.filesystem_max_depth
          return false if relative_path == "."

          relative_path.split(File::SEPARATOR).length > @configuration.filesystem_max_depth
        end

        def file_entry(pathname)
          stat = pathname.lstat
          {
            type: file_type(stat),
            size: stat.file? ? stat.size : nil,
            mtime_nsec: stat.mtime.nsec,
            mtime: stat.mtime.to_i,
            target: stat.symlink? ? pathname.readlink.to_s : nil,
            sha256: content_hash(pathname, stat),
            content: content_snapshot(pathname, stat)
          }.compact
        end

        def file_type(stat)
          return :file if stat.file?
          return :directory if stat.directory?
          return :symlink if stat.symlink?

          :other
        end

        def content_hash(pathname, stat)
          return nil unless stat.file?
          return nil if @configuration.filesystem_content_hash_bytes.to_i <= 0
          return nil if stat.size > @configuration.filesystem_content_hash_bytes

          Digest::SHA256.file(pathname.to_s).hexdigest
        rescue StandardError => error
          "#{error.class}: #{error.message}"
        end

        def content_snapshot(pathname, stat)
          return nil unless stat.file?
          return nil if @configuration.filesystem_content_hash_bytes.to_i <= 0
          return nil if stat.size > @configuration.filesystem_content_hash_bytes

          File.binread(pathname.to_s)
        rescue StandardError
          nil
        end
      end
    end
  end
end
