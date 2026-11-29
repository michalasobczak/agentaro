require "test_helper"
require_relative "../cli_contract"

module Cli
  class ClaudeCodeTest < ActiveSupport::TestCase
    include CliContract

    def build_adapter(command)
      Cli::ClaudeCode.new(command: command, timeout: 10)
    end
  end
end
