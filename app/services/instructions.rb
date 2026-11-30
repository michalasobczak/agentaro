require "digest"

# The system prompt a CLI gets for one run (SPEC 013 G3), from the owner's parts in order:
# the CLI's global prompt, the project's shared instructions, the project's prompt for this
# CLI and, in channels, the channel rules (last, so PASS keeps working).
#
# CLIs that take a system prompt only when a session starts (Codex, OpenCode) get changed
# instructions once, in front of the next message of a resumed session (G5).
module Instructions
  MAX_LENGTH = 20_000
  UPDATED_HEADER = "Updated instructions from the owner (they replace the instructions given earlier):"
  REMOVED_NOTE = "The instructions given earlier no longer apply."

  module_function

  def build(project, provider_key, rules: nil, cli: true)
    parts = []
    parts << CliProvider.find_by(key: provider_key)&.system_prompt if cli
    parts << project.shared_instructions
    parts << project.cli_prompt(provider_key) if cli
    parts << rules
    parts.map { |p| p.to_s.strip }.reject(&:empty?).join("\n\n").presence
  end

  # The owner set something for this CLI (header marker, G6).
  def custom?(project, provider_key)
    CliProvider.find_by(key: provider_key)&.system_prompt.present? || project.cli_prompt(provider_key).present?
  end

  def digest(text) = text.present? ? Digest::SHA256.hexdigest(text)[0, 16] : "none"

  # Records what `session` receives now and returns the prompt to send. `legacy` is what a
  # session created before SPEC 013 received (no CLI parts), so those are not re-sent needlessly.
  def deliver(adapter_class, session, combined:, legacy:, prompt:, resume:)
    previous = session.instructions_digest.presence || digest(legacy)
    session.instructions_digest = digest(combined)
    return prompt if !resume || adapter_class.system_prompt_on_resume? || previous == digest(combined)
    "#{UPDATED_HEADER}\n#{combined.presence || REMOVED_NOTE}\n\n---\n\n#{prompt}"
  end
end
