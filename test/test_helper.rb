ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module FakeCli
  FAKE = Rails.root.join("test/fixtures/files/fake_claude").to_s

  def fake_provider!
    CliProvider.create!(key: "claude_code", name: "Claude Code", command: FAKE, enabled: true)
  end

  def fake_opencode_provider!(default_model: "vendor/default")
    CliProvider.create!(key: "opencode", name: "OpenCode", command: FAKE, enabled: true, default_model: default_model)
  end

  def with_fake_env(vars)
    vars.each { |k, v| ENV[k.to_s] = v.to_s }
    yield
  ensure
    vars.each_key { |k| ENV.delete(k.to_s) }
  end
end

module ActiveSupport
  class TestCase
    parallelize(workers: 1)
    include FakeCli
  end
end

class ActionDispatch::IntegrationTest
  include FakeCli
end
