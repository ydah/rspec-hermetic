# frozen_string_literal: true

require_relative "../stable_value"
require_relative "../resource_tracker"
require_relative "base"

module RSpec
  module Hermetic
    module Probe
      class Resources < Base
        def capture(_context)
          {}.tap do |values|
            values["threads"] = thread_snapshot
            values["io"] = io_snapshot
            values["child_processes"] = child_process_snapshot if @configuration.resource_process_probe
            capture_active_record(values)
          end
        end

        private

        def thread_snapshot
          Thread.list.filter_map do |thread|
            next if thread == Thread.current
            next unless thread.alive?

            {
              object_id: thread.object_id,
              status: thread.status,
              name: thread.name,
              backtrace: thread.backtrace&.first,
              origin: ResourceTracker.origin_for(thread)&.first
            }
          end.sort_by { |entry| entry[:object_id] }
        end

        def io_snapshot
          ObjectSpace.each_object(IO).filter_map do |io|
            next if io.closed?

            {
              fileno: safe_fileno(io),
              class: io.class.name,
              path: safe_path(io),
              origin: ResourceTracker.origin_for(io)&.first
            }
          end.sort_by { |entry| [entry[:fileno].to_i, entry[:path].to_s] }
        end

        def safe_fileno(io)
          io.fileno
        rescue IOError
          nil
        end

        def safe_path(io)
          io.path if io.respond_to?(:path)
        rescue IOError
          nil
        end

        def capture_active_record(values)
          return unless defined?(::ActiveRecord::Base) && ::ActiveRecord::Base.respond_to?(:connection_pool)

          pool = ::ActiveRecord::Base.connection_pool
          values["ActiveRecord::Base.connection_pool.stat"] = StableValue.capture(pool.stat) if pool.respond_to?(:stat)
          if pool.respond_to?(:connections)
            values["ActiveRecord::Base.connection_pool.connections.size"] = pool.connections.size
          end
          if ::ActiveRecord::Base.respond_to?(:connection) &&
             ::ActiveRecord::Base.connection.respond_to?(:open_transactions)
            values["ActiveRecord::Base.connection.open_transactions"] =
              ::ActiveRecord::Base.connection.open_transactions
          end
        rescue StandardError => error
          values["ActiveRecord::Base"] = "#{error.class}: #{error.message}"
        end

        def child_process_snapshot
          tracked = ResourceTracker.tracked_processes.map do |entry|
            {
              pid: entry.fetch(:pid),
              stat: "tracked",
              command: entry.fetch(:command),
              origin: entry.fetch(:origin)&.first
            }
          end

          (tracked + ps_child_process_snapshot).uniq { |entry| entry[:pid] }.sort_by { |entry| entry[:pid].to_i }
        end

        def ps_child_process_snapshot
          IO.popen(%w[ps -o pid= -o ppid= -o stat= -o command=], err: File::NULL, &:read).lines.filter_map do |line|
            pid, ppid, stat, command = line.strip.split(/\s+/, 4)
            next unless ppid.to_i == Process.pid
            next if command&.include?("ps -o pid=")

            {
              pid: pid.to_i,
              stat: stat,
              command: command
            }
          end
        rescue StandardError => error
          []
        end
      end
    end
  end
end
