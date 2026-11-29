# The :async queue keeps jobs in process memory. After a server restart, "pending"
# answers no longer have a job - mark them as interrupted (SPEC 002, risks).
# Queued user messages go back to "ok": the next turn's prompt collects all user
# messages since the last model answer, so they are not lost.
Rails.application.config.after_initialize do
  next unless defined?(Rails::Server)
  begin
    Message.pending.update_all(status: "error",
                               content: "Interrupted: the server was restarted while the model was answering.")
    Message.where(status: "queued").update_all(status: "ok")
  rescue ActiveRecord::ActiveRecordError
    # database not migrated yet - nothing to clean up
  end
end
