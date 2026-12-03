# Process-wide runtime state and detached work. Initializers are not reloaded, so what is
# defined here survives code reloading in development.
module AgentaroRuntime
  # Running turns and races (ConversationTurn, Discussion::Race) - kept here so that a code
  # reload does not forget running CLI processes (Stop must still find them).
  TURNS = {}
  TURNS_LOCK = Mutex.new
  RACES = {}
  SCHEDULED = {}
  GENERATION = Hash.new(0)
  RACES_LOCK = Mutex.new
  # SPEC 016: channel id => :scheduled while its next Summary paragraph is pending or being written.
  SUMMARIES = {}
  SUMMARIES_LOCK = Mutex.new

  ACTIVE_LOCK = Mutex.new
  @active = 0

  # Long CLI work (minutes) runs in a plain thread with its own database connection,
  # outside the Rails executor: inside it, a code reload in development waits for the work
  # and every request hangs meanwhile (seen when a file changed during a Codex statement).
  # While any such work runs, code reloading is postponed instead (config/application.rb),
  # because unloading classes under running code breaks it (NameError on its own constants).
  def self.detach(label)
    ACTIVE_LOCK.synchronize { @active += 1 }
    Thread.new do
      Thread.current.name = label
      ActiveRecord::Base.connection_pool.with_connection { yield }
    rescue Exception => e # rubocop:disable Lint/RescueException - a dead thread must leave a trace
      Rails.logger.error("[#{label}] #{e.class}: #{e.message}\n#{e.backtrace&.first(10)&.join("\n")}")
    ensure
      ACTIVE_LOCK.synchronize { @active -= 1 }
    end
  end

  def self.busy? = ACTIVE_LOCK.synchronize { @active.positive? }
end
