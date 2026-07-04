# frozen_string_literal: true

require_relative "../stable_value"
require_relative "base"

module RSpec
  module Hermetic
    module Probe
      class Rails < Base
        def capture(_context)
          {}.tap do |values|
            capture_i18n(values)
            capture_time_zone(values)
            capture_rails_config(values)
            capture_rails_cache(values)
            capture_action_mailer(values)
            capture_active_job(values)
            capture_action_controller(values)
            capture_current_attributes(values)
          end
        end

        private

        def capture_i18n(values)
          return unless Object.const_defined?(:I18n)

          values["I18n.locale"] = ::I18n.locale
          values["I18n.default_locale"] = ::I18n.default_locale
        rescue StandardError => error
          values["I18n"] = "#{error.class}: #{error.message}"
        end

        def capture_time_zone(values)
          return unless Object.const_defined?(:Time) && ::Time.respond_to?(:zone)

          values["Time.zone"] = StableValue.capture(::Time.zone)
        rescue StandardError => error
          values["Time.zone"] = "#{error.class}: #{error.message}"
        end

        def capture_rails_cache(values)
          return unless Object.const_defined?(:Rails) && ::Rails.respond_to?(:cache)

          cache = ::Rails.cache
          values["Rails.cache.class"] = cache.class.name
          values["Rails.cache.size"] = cache.size if cache.respond_to?(:size)
          values["Rails.cache.keys"] = StableValue.capture(cache.keys.sort) if cache.respond_to?(:keys)
          capture_memory_cache_data(values, cache)
        rescue StandardError => error
          values["Rails.cache"] = "#{error.class}: #{error.message}"
        end

        def capture_rails_config(values)
          return unless Object.const_defined?(:Rails) &&
                        ::Rails.respond_to?(:application) &&
                        ::Rails.application.respond_to?(:config)

          config = ::Rails.application.config
          @configuration.rails_config_paths.each do |path|
            values["Rails.application.config.#{path}"] = StableValue.capture(read_path(config, path))
          rescue StandardError => error
            values["Rails.application.config.#{path}"] = "#{error.class}: #{error.message}"
          end
        rescue StandardError => error
          values["Rails.application.config"] = "#{error.class}: #{error.message}"
        end

        def capture_action_mailer(values)
          return unless defined?(::ActionMailer::Base) && ::ActionMailer::Base.respond_to?(:deliveries)

          values["ActionMailer::Base.deliveries.size"] = ::ActionMailer::Base.deliveries.size
        rescue StandardError => error
          values["ActionMailer::Base.deliveries"] = "#{error.class}: #{error.message}"
        end

        def capture_active_job(values)
          return unless defined?(::ActiveJob::Base) && ::ActiveJob::Base.respond_to?(:queue_adapter)

          adapter = ::ActiveJob::Base.queue_adapter
          values["ActiveJob::Base.queue_adapter"] = adapter.class.name
          values["ActiveJob::Base.enqueued_jobs.size"] = adapter.enqueued_jobs.size if adapter.respond_to?(:enqueued_jobs)
        rescue StandardError => error
          values["ActiveJob::Base"] = "#{error.class}: #{error.message}"
        end

        def capture_action_controller(values)
          return unless defined?(::ActionController::Base)

          base = ::ActionController::Base
          if base.respond_to?(:allow_forgery_protection)
            values["ActionController::Base.allow_forgery_protection"] = base.allow_forgery_protection
          end
        rescue StandardError => error
          values["ActionController::Base"] = "#{error.class}: #{error.message}"
        end

        def capture_current_attributes(values)
          return unless defined?(::ActiveSupport::CurrentAttributes)

          ObjectSpace.each_object(Class) do |klass|
            next unless klass < ::ActiveSupport::CurrentAttributes

            values["#{klass.name}.attributes"] = StableValue.capture(klass.instance.attributes)
          rescue StandardError => error
            values["#{klass.name}.attributes"] = "#{error.class}: #{error.message}"
          end
        end

        def capture_memory_cache_data(values, cache)
          return unless cache.instance_variable_defined?(:@data)

          data = cache.instance_variable_get(:@data)
          return unless data.respond_to?(:keys)

          values["Rails.cache.memory.keys"] = StableValue.capture(data.keys.map(&:to_s).sort)
          values["Rails.cache.memory.values"] = StableValue.capture(
            data.to_h do |key, entry|
              [key.to_s, cache_entry_value(entry)]
            end
          )
        end

        def cache_entry_value(entry)
          return entry.value if entry.respond_to?(:value)

          entry
        rescue StandardError
          entry.inspect
        end

        def read_path(object, path)
          path.split(".").reduce(object) do |current, segment|
            if current.respond_to?(segment)
              current.public_send(segment)
            elsif current.respond_to?(:[])
              current[segment.to_sym] || current[segment]
            else
              raise NoMethodError, "undefined config path segment #{segment.inspect}"
            end
          end
        end
      end
    end
  end
end
