# frozen_string_literal: true

require_relative "../stable_value"
require_relative "base"

module RSpec
  module Hermetic
    module Probe
      class Constants < Base
        def capture(_context)
          roots = constant_roots
          @seen = {}
          @entry_count = 0
          roots.each_with_object({}) do |(mod, prefix), values|
            capture_module(values, mod, prefix, @configuration.constants_max_depth)
          end
        end

        private

        def constant_roots
          namespaces = Array(@configuration.constant_namespaces)
          return [[Object, nil]] if namespaces.empty?

          namespaces.filter_map { |namespace| resolve_namespace(namespace) }
        end

        def resolve_namespace(namespace)
          case namespace
          when Module
            [namespace, namespace.name]
          else
            mod = namespace.to_s.split("::").reject(&:empty?).inject(Object) do |parent, name|
              parent.const_get(name, false)
            end
            [mod, namespace.to_s]
          end
        rescue NameError
          nil
        end

        def capture_module(values, mod, prefix, depth)
          return if @seen[mod.object_id]

          @seen[mod.object_id] = true
          mod.constants(false).each do |const_name|
            full_name = [prefix, const_name].compact.join("::")
            next if excluded?(full_name)

            increment_entry_count!
            value = mod.const_get(const_name, false)
            values[full_name] = capture_value(value)
            capture_module(values, value, full_name, depth - 1) if depth.positive? && value.is_a?(Module)
          rescue NameError, StandardError
            values[full_name] = :unreadable
          end
        end

        def excluded?(full_name)
          @configuration.constant_exclude_patterns.any? do |pattern|
            pattern.is_a?(Regexp) ? pattern.match?(full_name) : File.fnmatch?(pattern.to_s, full_name)
          end
        end

        def increment_entry_count!
          @entry_count += 1
          return if @entry_count <= @configuration.constants_max_entries

          raise Error, "constants probe exceeded #{@configuration.constants_max_entries} entries"
        end

        def capture_value(value)
          return StableValue.capture(value) unless @configuration.constants_graph

          {
            value: StableValue.capture(value),
            reachable_graph: StableValue.reachable_graph_fingerprint(
              value,
              max_depth: @configuration.constants_graph_max_depth,
              max_nodes: @configuration.constants_graph_max_nodes
            )
          }
        end
      end
    end
  end
end
