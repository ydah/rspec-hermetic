# frozen_string_literal: true

module RSpec
  module Hermetic
    module ResourceTracker
      ORIGIN_IVAR = :@rspec_hermetic_origin

      module ThreadSingletonMethods
        def new(*args, **kwargs, &block)
          super.tap { |thread| RSpec::Hermetic::ResourceTracker.annotate(thread) }
        end

        def start(*args, **kwargs, &block)
          super.tap { |thread| RSpec::Hermetic::ResourceTracker.annotate(thread) }
        end
      end

      module IOSingletonMethods
        def open(*args, **kwargs)
          if block_given?
            super(*args, **kwargs) do |io|
              RSpec::Hermetic::ResourceTracker.annotate(io)
              yield io
            end
          else
            super.tap { |io| RSpec::Hermetic::ResourceTracker.annotate(io) }
          end
        end
      end

      module ProcessSingletonMethods
        def spawn(*args, **kwargs)
          super.tap do |pid|
            RSpec::Hermetic::ResourceTracker.annotate_process(pid, args)
          end
        end
      end

      module_function

      def install!
        return if @installed

        Thread.singleton_class.prepend(ThreadSingletonMethods)
        IO.singleton_class.prepend(IOSingletonMethods)
        File.singleton_class.prepend(IOSingletonMethods)
        Process.singleton_class.prepend(ProcessSingletonMethods)
        @installed = true
      end

      def start!
        install!
        @active = true
      end

      def stop!
        @active = false
      end

      def annotate(resource)
        return resource unless @active
        return resource if resource.instance_variable_defined?(ORIGIN_IVAR)

        resource.instance_variable_set(ORIGIN_IVAR, caller_locations(2, 8).map(&:to_s))
        resource
      rescue StandardError
        resource
      end

      def annotate_process(pid, command)
        return pid unless @active

        process_origins[pid] = {
          pid: pid,
          command: command.flatten.map(&:to_s).join(" "),
          origin: caller_locations(2, 8).map(&:to_s)
        }
        pid
      rescue StandardError
        pid
      end

      def origin_for(resource)
        resource.instance_variable_get(ORIGIN_IVAR) if resource.instance_variable_defined?(ORIGIN_IVAR)
      rescue StandardError
        nil
      end

      def tracked_processes
        process_origins.values.filter_map do |entry|
          next unless process_alive?(entry.fetch(:pid))

          entry
        end
      end

      def process_origins
        @process_origins ||= {}
      end

      def process_alive?(pid)
        Process.kill(0, pid)
        true
      rescue Errno::ESRCH, Errno::ECHILD
        false
      rescue Errno::EPERM
        true
      end
    end
  end
end
