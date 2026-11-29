require "test_helper"
require_relative "../support/channel_test_helpers"

# Owner report: the participant bar did not show correctly who is working.
# Every bar broadcast must render the states as they are in the database at that moment.
class ParticipantStatesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ChannelTestHelpers

  class BarRecorder
    attr_reader :frames

    def initialize = @frames = []

    def broadcast_replace_to(_stream, target:, locals:, **)
      return unless target == "participants-bar"
      @frames << locals[:conversation].participants.to_h { |p| [p.provider_key, p.state] }
    end

    def method_missing(name, *) = name.to_s.start_with?("broadcast") ? nil : super
    def respond_to_missing?(name, priv = false) = name.to_s.start_with?("broadcast") || super
  end

  test "the bar shows thinking, then the speaker and who passed" do
    provider!("claude_code", says: "PASS", delay: 0.2)
    provider!("codex", says: "Codex has a point to make here.", delay: 0.8, tail: 0.5)
    channel = channel!
    channel.participants.find_by(provider_key: "opencode")&.destroy
    owner_says(channel, "Thoughts?")
    channel.participants.load # a loaded association must not freeze the bar

    recorder = BarRecorder.new
    Discussion::Race.new(channel, broadcaster: recorder).run

    frames = recorder.frames
    assert frames.include?({ "claude_code" => "thinking", "codex" => "thinking" }), frames.inspect
    assert frames.any? { |f| f["codex"] == "speaking" }, "codex never shown speaking: #{frames.inspect}"
    assert frames.any? { |f| f["claude_code"] == "passed" }, "claude never shown passed: #{frames.inspect}"
    assert_equal({ "claude_code" => "passed", "codex" => "idle" }, frames.last)
    assert_equal frames.last, channel.participants.reload.to_h { |p| [p.provider_key, p.state] }
  end
end
