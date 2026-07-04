# frozen_string_literal: true

require_relative "allowlist"

module RSpec
  module Hermetic
    class Configuration
      attr_accessor :probes,
                    :on_pollution,
                    :root_path,
                    :constant_namespaces,
                    :constant_exclude_patterns,
                    :constants_max_depth,
                    :constants_max_entries,
                    :constants_graph,
                    :constants_graph_max_depth,
                    :constants_graph_max_nodes,
                    :filesystem_paths,
                    :filesystem_exclude_patterns,
                    :filesystem_content_hash_bytes,
                    :filesystem_max_entries,
                    :filesystem_max_depth,
                    :forensic,
                    :randomness_seed_probe,
                    :resource_process_probe,
                    :rails_config_paths,
                    :probe_sampling,
                    :report_probe_errors,
                    :candidate_report_path,
                    :auto_reset,
                    :track_resource_origins
      attr_reader :allowlist

      def initialize
        @probes = %i[env constants globals ruby_runtime rails time randomness resources]
        @on_pollution = :risky
        @root_path = Dir.pwd
        @constant_namespaces = []
        @constant_exclude_patterns = []
        @constants_max_depth = 0
        @constants_max_entries = 1_000
        @constants_graph = true
        @constants_graph_max_depth = 3
        @constants_graph_max_nodes = 1_000
        @filesystem_paths = ["."]
        @filesystem_exclude_patterns = %w[
          .git
          .git/**
          .bundle
          .bundle/**
          vendor/bundle
          vendor/bundle/**
          node_modules
          node_modules/**
        ]
        @filesystem_content_hash_bytes = 64 * 1024
        @filesystem_max_entries = 1_000
        @filesystem_max_depth = nil
        @forensic = false
        @randomness_seed_probe = false
        @resource_process_probe = false
        @rails_config_paths = %w[
          cache_store
          time_zone
          active_job.queue_adapter
          action_mailer.delivery_method
          action_controller.allow_forgery_protection
          i18n.default_locale
        ]
        @probe_sampling = {}
        @report_probe_errors = true
        @candidate_report_path = "tmp/rspec_hermetic_candidates.json"
        @auto_reset = false
        @track_resource_origins = true
        @allowlist = Allowlist.new
        @allowlist.path "tmp/**", "log/**", ".rspec_status", "coverage/**"
      end

      def allow
        yield allowlist
      end

      def probe_interval(name)
        interval = probe_sampling.fetch(name.to_sym, 1).to_i
        interval.positive? ? interval : 1
      end

      def auto_reset_probe?(name)
        auto_reset == true || Array(auto_reset).map(&:to_sym).include?(name.to_sym)
      end
    end
  end
end
