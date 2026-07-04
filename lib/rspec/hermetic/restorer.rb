# frozen_string_literal: true

require "fileutils"

require_relative "change"

module RSpec
  module Hermetic
    class Restorer
      def initialize(configuration)
        @configuration = configuration
      end

      def restore(change_set, before_snapshot, context: nil)
        restore_env(before_snapshot) if reset?(:env)
        restore_globals(before_snapshot) if reset?(:globals)
        restore_ruby_runtime(before_snapshot) if reset?(:ruby_runtime)
        restore_rails(before_snapshot) if reset?(:rails)
        restore_time(context) if reset?(:time)
        restore_randomness(before_snapshot) if reset?(:randomness)
        restore_constants(change_set) if reset?(:constants)
        restore_resources(change_set) if reset?(:resources)
        restore_filesystem(change_set) if reset?(:filesystem)
      end

      private

      def reset?(probe)
        @configuration.auto_reset_probe?(probe)
      end

      def restore_env(before_snapshot)
        before = before_snapshot.data.fetch(:env, {})
        ENV.replace(before)
      end

      def restore_globals(before_snapshot)
        before = before_snapshot.data.fetch(:globals, {})
        $LOAD_PATH.replace(before["$LOAD_PATH"]) if before["$LOAD_PATH"].is_a?(Array)
        $LOADED_FEATURES.replace(before["$LOADED_FEATURES"]) if before["$LOADED_FEATURES"].is_a?(Array)
        $PROGRAM_NAME = before["$PROGRAM_NAME"] if before.key?("$PROGRAM_NAME")
        $VERBOSE = before["$VERBOSE"] if before.key?("$VERBOSE")
        $DEBUG = before["$DEBUG"] if before.key?("$DEBUG")
      end

      def restore_ruby_runtime(before_snapshot)
        before = before_snapshot.data.fetch(:ruby_runtime, {})
        $VERBOSE = before["$VERBOSE"] if before.key?("$VERBOSE")
        $DEBUG = before["$DEBUG"] if before.key?("$DEBUG")
        GC.stress = before["GC.stress"] if before.key?("GC.stress")
        Thread.abort_on_exception = before["Thread.abort_on_exception"] if before.key?("Thread.abort_on_exception")
        Thread.report_on_exception = before["Thread.report_on_exception"] if before.key?("Thread.report_on_exception")
        restore_warnings(before)
      end

      def restore_warnings(before)
        before.each do |key, value|
          next unless key.start_with?("Warning[:")
          next unless defined?(Warning)

          category = key[/Warning\[:(.+)\]/, 1]&.to_sym
          Warning[category] = value unless category.nil? || value == :unsupported
        rescue ArgumentError
          nil
        end
      end

      def restore_rails(before_snapshot)
        before = before_snapshot.data.fetch(:rails, {})
        restore_i18n(before)
        restore_time_zone(before)
        restore_rails_config(before)
        restore_action_mailer(before)
      end

      def restore_i18n(before)
        return unless Object.const_defined?(:I18n)

        ::I18n.locale = before["I18n.locale"] if before.key?("I18n.locale") && ::I18n.respond_to?(:locale=)
        if before.key?("I18n.default_locale") && ::I18n.respond_to?(:default_locale=)
          ::I18n.default_locale = before["I18n.default_locale"]
        end
      rescue StandardError
        nil
      end

      def restore_time_zone(before)
        return unless Object.const_defined?(:Time) && ::Time.respond_to?(:zone=)

        ::Time.zone = before["Time.zone"] if before.key?("Time.zone")
      rescue StandardError
        nil
      end

      def restore_rails_config(before)
        return unless Object.const_defined?(:Rails) &&
                      ::Rails.respond_to?(:application) &&
                      ::Rails.application.respond_to?(:config)

        before.each do |key, value|
          next unless key.start_with?("Rails.application.config.")

          path = key.delete_prefix("Rails.application.config.")
          write_path(::Rails.application.config, path, value)
        rescue StandardError
          nil
        end
      end

      def restore_action_mailer(before)
        return unless defined?(::ActionMailer::Base) && ::ActionMailer::Base.respond_to?(:deliveries)
        return unless before.key?("ActionMailer::Base.deliveries.size")

        ::ActionMailer::Base.deliveries.slice!(before["ActionMailer::Base.deliveries.size"]..)
      rescue StandardError
        nil
      end

      def restore_time(context)
        context.travel_back if context.respond_to?(:travel_back)
      rescue StandardError
        nil
      end

      def restore_randomness(before_snapshot)
        before = before_snapshot.data.fetch(:randomness, {})
        Kernel.srand(before["Kernel.srand.seed"]) if before.key?("Kernel.srand.seed")
      end

      def restore_constants(change_set)
        change_set.changes.select { |change| change.probe == :constants }.each do |change|
          if change.addition?
            remove_constant(change.key)
          elsif restorable_value?(change.before)
            set_constant(change.key, deep_dup(change.before))
          end
        end
      end

      def restore_resources(change_set)
        change_set.changes.select { |change| change.probe == :resources }.each do |change|
          restore_threads(change) if change.key == "threads"
          restore_io(change) if change.key == "io"
          restore_child_processes(change) if change.key == "child_processes"
        end
      end

      def restore_threads(change)
        before_ids = Array(change.before).map { |entry| entry[:object_id] || entry["object_id"] }
        after_ids = Array(change.after).map { |entry| entry[:object_id] || entry["object_id"] }
        leaked_ids = after_ids - before_ids
        Thread.list.each do |thread|
          next unless leaked_ids.include?(thread.object_id)
          next if thread == Thread.current

          thread.kill
          thread.join(0.1)
        end
      end

      def restore_io(change)
        before_fds = Array(change.before).map { |entry| entry[:fileno] || entry["fileno"] }
        after_fds = Array(change.after).map { |entry| entry[:fileno] || entry["fileno"] }
        leaked_fds = after_fds - before_fds
        ObjectSpace.each_object(IO) do |io|
          next if io.closed?
          next unless leaked_fds.include?(io.fileno)

          io.close
        rescue IOError
          nil
        end
      end

      def restore_filesystem(change_set)
        changes = change_set.changes.select { |change| change.probe == :filesystem }
        remove_added_paths(changes.select(&:addition?))
        restore_removed_or_modified_paths(changes.reject(&:addition?))
      end

      def restore_child_processes(change)
        before_pids = Array(change.before).map { |entry| entry[:pid] || entry["pid"] }
        after_pids = Array(change.after).map { |entry| entry[:pid] || entry["pid"] }
        leaked_pids = after_pids - before_pids
        leaked_pids.each { |pid| terminate_child_process(pid) }
      end

      def terminate_child_process(pid)
        Process.kill("TERM", pid)
        10.times do
          return if Process.waitpid(pid, Process::WNOHANG)

          sleep 0.02
        rescue Errno::ECHILD
          return
        end
        Process.kill("KILL", pid)
        Process.waitpid(pid)
      rescue Errno::ESRCH, Errno::ECHILD, Errno::EPERM
        nil
      end

      def remove_added_paths(changes)
        changes.sort_by { |change| -change.key.to_s.count(File::SEPARATOR) }.each do |change|
          path = safe_filesystem_path(change.key)
          FileUtils.rm_rf(path) if path
        end
      end

      def restore_removed_or_modified_paths(changes)
        changes.sort_by { |change| change.key.to_s.count(File::SEPARATOR) }.each do |change|
          path = safe_filesystem_path(change.key)
          next unless path

          if change.removal? || change.mutation?
            restore_filesystem_entry(path, change.before)
          end
        end
      end

      def restore_filesystem_entry(path, entry)
        return if entry.equal?(Change::MISSING)

        case entry_value(entry, :type)
        when :directory, "directory"
          FileUtils.mkdir_p(path)
        when :file, "file"
          restore_file(path, entry)
        when :symlink, "symlink"
          restore_symlink(path, entry)
        end
        restore_mtime(path, entry)
      end

      def restore_file(path, entry)
        FileUtils.mkdir_p(File.dirname(path))
        content = entry_value(entry, :content)
        return unless content

        File.binwrite(path, content)
      end

      def restore_symlink(path, entry)
        target = entry_value(entry, :target)
        return unless target

        FileUtils.mkdir_p(File.dirname(path))
        FileUtils.rm_f(path)
        File.symlink(target, path)
      rescue NotImplementedError
        nil
      end

      def restore_mtime(path, entry)
        return unless File.exist?(path) || File.symlink?(path)

        mtime = entry_value(entry, :mtime)
        return unless mtime

        File.utime(mtime, mtime, path)
      rescue StandardError
        nil
      end

      def safe_filesystem_path(key)
        root = File.expand_path(@configuration.root_path)
        path = File.expand_path(key, root)
        return unless path == root || path.start_with?("#{root}#{File::SEPARATOR}")

        path
      end

      def entry_value(entry, key)
        entry[key] || entry[key.to_s]
      end

      def remove_constant(name)
        parent, const_name = constant_parent(name)
        parent.__send__(:remove_const, const_name) if parent.const_defined?(const_name, false)
      rescue StandardError
        nil
      end

      def set_constant(name, value)
        parent, const_name = constant_parent(name)
        parent.__send__(:remove_const, const_name) if parent.const_defined?(const_name, false)
        parent.const_set(const_name, value)
      rescue StandardError
        nil
      end

      def constant_parent(name)
        parts = name.to_s.split("::")
        const_name = parts.pop
        parent = parts.reject(&:empty?).reduce(Object) { |mod, part| mod.const_get(part, false) }
        [parent, const_name.to_sym]
      end

      def restorable_value?(value)
        value.equal?(Change::MISSING) || value.nil? || value == true || value == false ||
          value.is_a?(Symbol) || value.is_a?(Numeric) || value.is_a?(String) ||
          value.is_a?(Array) || value.is_a?(Hash)
      end

      def deep_dup(value)
        Marshal.load(Marshal.dump(value))
      rescue StandardError
        value
      end

      def write_path(object, path, value)
        segments = path.split(".")
        target = segments[0...-1].reduce(object) { |current, segment| read_segment(current, segment) }
        last = segments.last
        if target.respond_to?(:"#{last}=")
          target.public_send(:"#{last}=", value)
        elsif target.respond_to?(:[]=)
          target[last.to_sym] = value
        end
      end

      def read_segment(object, segment)
        return object.public_send(segment) if object.respond_to?(segment)
        return object[segment.to_sym] if object.respond_to?(:[])

        raise NoMethodError, "undefined segment #{segment.inspect}"
      end
    end
  end
end
