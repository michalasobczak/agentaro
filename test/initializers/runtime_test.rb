require "test_helper"

# Detached CLI work marks the process busy, which postpones code reloading in development.
class RuntimeTest < ActiveSupport::TestCase
  test "detached work keeps the runtime busy until it ends" do
    gate = Queue.new
    refute AgentaroRuntime.busy?
    thread = AgentaroRuntime.detach("test") { gate.pop }
    assert AgentaroRuntime.busy?
    gate << :go
    thread.join(5)
    refute AgentaroRuntime.busy?
  end

  test "an exception in detached work is logged and still releases the busy flag" do
    AgentaroRuntime.detach("test-fail") { raise "boom" }.join(5)
    refute AgentaroRuntime.busy?
  end
end
