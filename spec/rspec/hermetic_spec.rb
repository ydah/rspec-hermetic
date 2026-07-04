# frozen_string_literal: true

require "tmpdir"
require "English"
require "json"
require "rbconfig"
require "stringio"
require "rspec/hermetic/corpus_evaluation"
require "rspec/hermetic/verify_task"
require "rspec/hermetic/evaluation"

RSpec.describe RSpec::Hermetic do
  FakeExample = Struct.new(:metadata, :full_description, :location, :block, keyword_init: true) do
    attr_reader :messages, :exception

    def initialize(**kwargs)
      super
      @messages = []
      self.metadata ||= {}
      self.full_description ||= "fake example"
      self.location ||= "spec/fake_spec.rb:1"
    end

    def run
      block.call
    rescue StandardError => error
      @exception = error
      raise
    end

    def reporter
      self
    end

    def message(text)
      messages << text
    end
  end

  it "has a version number" do
    expect(described_class::VERSION).not_to be nil
  end

  it "keeps the generated Rspec namespace as a compatibility alias" do
    expect(Rspec::Hermetic).to be(described_class)
  end

  it "fails an example that leaves ENV changed when configured to fail" do
    config = configuration_for(:env, on_pollution: :fail)
    example = fake_example { ENV["RSPEC_HERMETIC_SPEC"] = "dirty" }

    expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }
      .to raise_error(RSpec::Hermetic::Error, /ENV\["RSPEC_HERMETIC_SPEC"\]/)
  ensure
    ENV.delete("RSPEC_HERMETIC_SPEC")
  end

  it "honors ENV allowlist patterns" do
    config = configuration_for(:env, on_pollution: :fail)
    config.allow { |allow| allow.env "RSPEC_HERMETIC_*" }
    example = fake_example { ENV["RSPEC_HERMETIC_SPEC"] = "allowed" }

    expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }.not_to raise_error
  ensure
    ENV.delete("RSPEC_HERMETIC_SPEC")
  end

  it "honors example metadata allowances" do
    config = configuration_for(:env, on_pollution: :fail)
    example = fake_example(metadata: { hermetic: { allow: [:env] } }) do
      ENV["RSPEC_HERMETIC_SPEC"] = "allowed"
    end

    expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }.not_to raise_error
  ensure
    ENV.delete("RSPEC_HERMETIC_SPEC")
  end

  it "reports pollution instead of failing in report mode" do
    config = configuration_for(:env, on_pollution: :report)
    example = fake_example { ENV["RSPEC_HERMETIC_SPEC"] = "reported" }

    RSpec::Hermetic::Runner.new(config).call(example, nil)

    expect(example.messages.join("\n")).to include("POLLUTER")
    expect(example.messages.join("\n")).to include("ENV[\"RSPEC_HERMETIC_SPEC\"]")
  ensure
    ENV.delete("RSPEC_HERMETIC_SPEC")
  end

  it "detects leaked threads with the resources probe" do
    leaked_thread = nil
    config = configuration_for(:resources, on_pollution: :fail)
    example = fake_example do
      leaked_thread = Thread.new { sleep 5 }
      sleep 0.05
    end

    expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }
      .to raise_error(RSpec::Hermetic::Error, /threads/)
  ensure
    leaked_thread&.kill
    leaked_thread&.join
  end

  it "treats configured append-only constant mutations as warnings" do
    stub_const("HermeticAppendOnlyState", Module.new)
    HermeticAppendOnlyState.const_set(:STORE, [:existing])
    config = configuration_for(:constants, on_pollution: :fail)
    config.constant_namespaces = [HermeticAppendOnlyState]
    config.allow { |allow| allow.append_only "HermeticAppendOnlyState::STORE" }
    example = fake_example { HermeticAppendOnlyState::STORE << :added }

    expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }.not_to raise_error
  end

  it "does not hide non-append mutations behind append-only patterns" do
    stub_const("HermeticMutableState", Module.new)
    HermeticMutableState.const_set(:STORE, [:existing])
    config = configuration_for(:constants, on_pollution: :fail)
    config.constant_namespaces = [HermeticMutableState]
    config.allow { |allow| allow.append_only "HermeticMutableState::STORE" }
    example = fake_example { HermeticMutableState::STORE[0] = :changed }

    expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }
      .to raise_error(RSpec::Hermetic::Error, /HermeticMutableState::STORE/)
  end

  it "detects Kernel.srand changes when seed sampling is enabled" do
    original_seed = Kernel.srand
    Kernel.srand(original_seed)
    config = configuration_for(:randomness, on_pollution: :fail)
    config.randomness_seed_probe = true
    example = fake_example { Kernel.srand(12_345) }

    expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }
      .to raise_error(RSpec::Hermetic::Error, /Kernel\.srand\.seed/)
  ensure
    Kernel.srand(original_seed) if original_seed
  end

  it "detects wall-clock travel left behind" do
    original_now = Time.method(:now)
    config = configuration_for(:time, on_pollution: :fail)
    example = fake_example do
      Time.define_singleton_method(:now) { original_now.call + 3600 }
    end

    expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }
      .to raise_error(RSpec::Hermetic::Error, /clock\.wall_monotonic_offset_seconds/)
  ensure
    Time.define_singleton_method(:now, original_now) if original_now
  end

  it "captures Rails state through duck-typed framework objects" do
    i18n = Class.new do
      class << self
        attr_accessor :locale, :default_locale
      end
    end
    i18n.locale = :en
    i18n.default_locale = :en
    cache = Class.new do
      def initialize
        @data = {}
      end

      def write(key, value)
        @data[key] = value
      end

      def size
        @data.size
      end

      def keys
        @data.keys
      end
    end.new
    config_object = Struct.new(:cache_store, :time_zone, keyword_init: true)
                          .new(cache_store: :memory_store, time_zone: "UTC")
    application = Struct.new(:config, keyword_init: true).new(config: config_object)
    rails = Module.new
    rails.define_singleton_method(:application) { application }
    rails.define_singleton_method(:cache) { cache }
    stub_const("I18n", i18n)
    stub_const("Rails", rails)

    config = configuration_for(:rails, on_pollution: :fail)
    example = fake_example do
      I18n.locale = :ja
      Rails.cache.write("users/1", "cached")
      Rails.application.config.time_zone = "Asia/Tokyo"
    end

    expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }
      .to raise_error(RSpec::Hermetic::Error, /I18n\.locale|Rails\.cache|time_zone/)
  end

  it "detects filesystem changes under configured roots" do
    Dir.mktmpdir do |dir|
      config = configuration_for(:filesystem, on_pollution: :fail)
      config.root_path = dir
      config.filesystem_paths = ["."]
      example = fake_example { File.write(File.join(dir, "artifact.txt"), "dirty") }

      expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }
        .to raise_error(RSpec::Hermetic::Error, /artifact\.txt/)
    end
  end

  it "detects filesystem content changes even when the size is unchanged" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "artifact.txt"), "aaaa")
      config = configuration_for(:filesystem, on_pollution: :fail)
      config.root_path = dir
      config.filesystem_paths = ["."]
      example = fake_example { File.write(File.join(dir, "artifact.txt"), "bbbb") }

      expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }
        .to raise_error(RSpec::Hermetic::Error, /artifact\.txt/)
    end
  end

  it "reports probe errors even when no pollution diff is available" do
    Dir.mktmpdir do |dir|
      config = configuration_for(:filesystem, on_pollution: :report)
      config.root_path = dir
      config.filesystem_paths = ["."]
      config.filesystem_max_entries = 0
      example = fake_example {}

      RSpec::Hermetic::Runner.new(config).call(example, nil)

      expect(example.messages.join("\n")).to include("HERMETIC PROBE ERROR")
      expect(example.messages.join("\n")).to include("filesystem probe exceeded")
    end
  end

  it "writes forensic polluter/victim candidates" do
    Dir.mktmpdir do |dir|
      config = configuration_for(:env, on_pollution: :report)
      config.root_path = dir
      config.forensic = true
      config.candidate_report_path = "candidates.json"
      runner = RSpec::Hermetic::Runner.new(config)
      polluter = fake_example(location: "spec/polluter_spec.rb:1") do
        ENV["RSPEC_HERMETIC_FORENSIC"] = "dirty"
      end
      victim = fake_example(location: "spec/victim_spec.rb:2") do
        raise "victim failed"
      end

      runner.call(polluter, nil)
      expect { runner.call(victim, nil) }.to raise_error(RuntimeError, /victim failed/)

      candidates = JSON.parse(File.read(File.join(dir, "candidates.json")))
      expect(candidates).to include(
        include(
          "polluter" => "spec/polluter_spec.rb:1",
          "victim" => "spec/victim_spec.rb:2",
          "probe" => "env",
          "key" => "RSPEC_HERMETIC_FORENSIC"
        )
      )
    ensure
      ENV.delete("RSPEC_HERMETIC_FORENSIC")
    end
  end

  it "verifies candidates from JSON lines" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "candidates.jsonl")
      File.write(path, { polluter: "spec/polluter_spec.rb:1", victim: "spec/victim_spec.rb:2" }.to_json)
      output = StringIO.new
      task_class = Class.new(RSpec::Hermetic::VerifyTask) do
        attr_reader :runs

        def initialize(...)
          super
          @runs = []
        end

        private

        def run_rspec(locations)
          @runs << locations
          @runs.length == 1
        end
      end
      task = task_class.new(path, output: output)

      task.run

      expect(task.runs).to eq([["spec/victim_spec.rb:2"], ["spec/polluter_spec.rb:1", "spec/victim_spec.rb:2"]])
      expect(output.string).to include("MANIFEST spec/polluter_spec.rb:1 -> spec/victim_spec.rb:2")
    end
  end

  it "installs the hermetic hook outside existing around hooks" do
    script = <<~RUBY
      require "rspec/core"
      require "rspec/hermetic"

      RSpec.configure do |config|
        config.around(:each) do |example|
          example.run
          ENV["RSPEC_HERMETIC_HOOK_ORDER"] = "dirty"
        end

        RSpec::Hermetic.configure(config) do |hermetic|
          hermetic.probes = [:env]
          hermetic.on_pollution = :fail
        end
      end

      RSpec.describe("hook order") do
        it("runs") {}
      end

      status = RSpec::Core::Runner.run([])
      ENV.delete("RSPEC_HERMETIC_HOOK_ORDER")
      exit(status)
    RUBY

    output = IO.popen(["bundle", "exec", RbConfig.ruby, "-Ilib", "-e", script], err: [:child, :out], &:read)

    expect($CHILD_STATUS.exitstatus).to eq(1)
    expect(output).to include("RSPEC_HERMETIC_HOOK_ORDER")
  end

  it "auto-resets configured ENV pollution before raising" do
    config = configuration_for(:env, on_pollution: :fail)
    config.auto_reset = [:env]
    example = fake_example { ENV["RSPEC_HERMETIC_AUTO_RESET"] = "dirty" }

    expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }
      .to raise_error(RSpec::Hermetic::Error)
    expect(ENV).not_to have_key("RSPEC_HERMETIC_AUTO_RESET")
  end

  it "auto-resets leaked threads when configured" do
    config = configuration_for(:resources, on_pollution: :report)
    config.auto_reset = [:resources]
    leaked_thread = nil
    example = fake_example do
      leaked_thread = Thread.new { sleep 5 }
      sleep 0.05
    end

    RSpec::Hermetic::Runner.new(config).call(example, nil)

    expect(leaked_thread).not_to be_alive
  end

  it "auto-removes added filesystem entries when configured" do
    Dir.mktmpdir do |dir|
      config = configuration_for(:filesystem, on_pollution: :report)
      config.auto_reset = [:filesystem]
      config.root_path = dir
      config.filesystem_paths = ["."]
      path = File.join(dir, "artifact.txt")
      example = fake_example { File.write(path, "dirty") }

      RSpec::Hermetic::Runner.new(config).call(example, nil)

      expect(File).not_to exist(path)
    end
  end

  it "auto-restores modified and deleted filesystem entries when content was captured" do
    Dir.mktmpdir do |dir|
      modified = File.join(dir, "modified.txt")
      deleted = File.join(dir, "deleted.txt")
      File.write(modified, "before")
      File.write(deleted, "keep")
      config = configuration_for(:filesystem, on_pollution: :report)
      config.auto_reset = [:filesystem]
      config.root_path = dir
      config.filesystem_paths = ["."]
      example = fake_example do
        File.write(modified, "after!")
        File.delete(deleted)
      end

      RSpec::Hermetic::Runner.new(config).call(example, nil)

      expect(File.read(modified)).to eq("before")
      expect(File.read(deleted)).to eq("keep")
    end
  end

  it "auto-terminates leaked child processes when configured" do
    pid = nil
    config = configuration_for(:resources, on_pollution: :report)
    config.resource_process_probe = true
    config.auto_reset = [:resources]
    example = fake_example do
      pid = Process.spawn(RbConfig.ruby, "-e", "sleep 5")
      sleep 0.1
    end

    RSpec::Hermetic::Runner.new(config).call(example, nil)

    expect { Process.kill(0, pid) }.to raise_error(Errno::ESRCH)
  ensure
    begin
      Process.kill("KILL", pid) if pid
      Process.waitpid(pid) if pid
    rescue Errno::ECHILD, Errno::ESRCH
      nil
    end
  end

  it "records resource origin locations for leaked threads" do
    config = configuration_for(:resources, on_pollution: :report)
    leaked_thread = nil
    example = fake_example do
      leaked_thread = Thread.new { sleep 5 }
      sleep 0.05
    end

    RSpec::Hermetic::Runner.new(config).call(example, nil)
    message = example.messages.join("\n")

    expect(message).to include("origin")
    expect(message).to include("hermetic_spec.rb")
  ensure
    leaked_thread&.kill
    leaked_thread&.join
  end

  it "detects nested non-marshalable constant state through ObjectSpace graph fingerprints" do
    state_class = Class.new do
      def initialize
        @store = []
        define_singleton_method(:non_marshalable) { true }
      end

      def add(value)
        @store << value
      end
    end
    stub_const("HermeticGraphState", Module.new)
    HermeticGraphState.const_set(:STATE, state_class.new)
    config = configuration_for(:constants, on_pollution: :fail)
    config.constant_namespaces = [HermeticGraphState]

    example = fake_example { HermeticGraphState::STATE.add(:dirty) }

    expect { RSpec::Hermetic::Runner.new(config).call(example, nil) }
      .to raise_error(RSpec::Hermetic::Error, /HermeticGraphState::STATE/)
  end

  it "runs the seeded pollution evaluation with full recall" do
    Dir.mktmpdir do |dir|
      report = RSpec::Hermetic::Evaluation.new(output_path: File.join(dir, "evaluation.json")).run
      seeded = report.fetch("seeded_pollution")

      expect(seeded.fetch("recall")).to eq(1.0)
      expect(File).to exist(File.join(dir, "evaluation.json"))
    end
  end

  it "writes corpus evaluation reports with overhead and false alarm summaries" do
    Dir.mktmpdir do |dir|
      candidate_path = File.join(dir, "candidates.json")
      judgments_path = File.join(dir, "judgments.json")
      output_path = File.join(dir, "corpus.json")
      candidate = {
        "polluter" => "spec/polluter_spec.rb:1",
        "victim" => "spec/victim_spec.rb:2",
        "probe" => "env",
        "key" => "RSPEC_HERMETIC"
      }
      File.write(candidate_path, JSON.generate([candidate]))
      File.write(judgments_path, JSON.generate({ "spec/polluter_spec.rb:1|spec/victim_spec.rb:2|env|RSPEC_HERMETIC" => "false_alarm" }))

      report = RSpec::Hermetic::CorpusEvaluation.new(
        output_path: output_path,
        project_path: dir,
        baseline_command: "#{RbConfig.ruby} -e 'sleep 0.01'",
        hermetic_command: "#{RbConfig.ruby} -e 'sleep 0.01'",
        candidate_report_path: candidate_path,
        judgments_path: judgments_path
      ).run

      expect(report.fetch("candidate_count")).to eq(1)
      expect(report.fetch("overhead")).to include("ratio")
      expect(report.fetch("false_alarm")).to include("false_alarms" => 1)
      expect(File).to exist(output_path)
    end
  end

  it "detects pollution from Minitest tests through the adapter" do
    script = <<~RUBY
      require "minitest/autorun"
      require "rspec/hermetic/minitest"

      RSpec::Hermetic.configure_minitest do |hermetic|
        hermetic.probes = [:env]
        hermetic.on_pollution = :fail
      end

      class HermeticMinitestAdapterTest < Minitest::Test
        def test_pollutes_env
          ENV["RSPEC_HERMETIC_MINITEST"] = "dirty"
        end
      end
    RUBY

    output = IO.popen(clean_bundler_env, [RbConfig.ruby, "-Ilib", "-e", script], err: [:child, :out], &:read)

    expect($CHILD_STATUS.exitstatus).not_to eq(0)
    expect(output).to include("RSPEC_HERMETIC_MINITEST")
  end

  it "detects Timecop leaks when the gem is available" do
    skip "timecop gem is not installed" unless gem_available?("timecop")

    script = <<~RUBY
      gem "timecop"
      require "timecop"
      require "rspec/hermetic"

      config = RSpec::Hermetic::Configuration.new
      config.probes = [:time]
      config.on_pollution = :fail
      example = Struct.new(:metadata, :full_description, :location) do
        def run
          Timecop.freeze(Time.now + 3600)
        end
      end.new({}, "timecop", "timecop:1")

      RSpec::Hermetic::Runner.new(config).call(example, nil)
    RUBY

    output = IO.popen(clean_bundler_env, [RbConfig.ruby, "-Ilib", "-e", script], err: [:child, :out], &:read)

    expect($CHILD_STATUS.exitstatus).not_to eq(0)
    expect(output).to include("Timecop")
  end

  it "detects FactoryBot sequence changes when the gem is available" do
    skip "factory_bot gem is not installed" unless gem_available?("factory_bot")

    script = <<~RUBY
      gem "factory_bot"
      require "factory_bot"
      require "rspec/hermetic"

      FactoryBot.define do
        sequence(:hermetic_sequence) { |n| "user-\#{n}" }
      end

      config = RSpec::Hermetic::Configuration.new
      config.probes = [:randomness]
      config.on_pollution = :fail
      example = Struct.new(:metadata, :full_description, :location) do
        def run
          FactoryBot.generate(:hermetic_sequence)
        end
      end.new({}, "factory_bot", "factory_bot:1")

      RSpec::Hermetic::Runner.new(config).call(example, nil)
    RUBY

    output = IO.popen(clean_bundler_env, [RbConfig.ruby, "-Ilib", "-e", script], err: [:child, :out], &:read)

    expect($CHILD_STATUS.exitstatus).not_to eq(0)
    expect(output).to include("FactoryBot")
  end

  def configuration_for(*probes, on_pollution:)
    RSpec::Hermetic::Configuration.new.tap do |config|
      config.probes = probes
      config.on_pollution = on_pollution
    end
  end

  def fake_example(metadata: {}, location: "spec/fake_spec.rb:1", &block)
    FakeExample.new(metadata: metadata, location: location, block: block)
  end

  def clean_bundler_env
    ENV.keys.grep(/\ABUNDLE/).to_h { |key| [key, nil] }.merge("RUBYOPT" => nil)
  end

  def gem_available?(name)
    Gem::Specification.find_by_name(name)
    true
  rescue Gem::LoadError
    false
  end
end
