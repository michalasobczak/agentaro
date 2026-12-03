require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Agentaro2
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # Agentaro runs on the owner's machine: show times in its time zone (TZ, else the system's,
    # e.g. /etc/localtime -> .../zoneinfo/Europe/Warsaw). SPEC 016's hourly and daily summaries
    # follow the owner's clock too. Tests stay in UTC.
    local_zone = ENV["TZ"].presence || (File.readlink("/etc/localtime")[%r{zoneinfo/(.+)\z}, 1] rescue nil)
    config.time_zone = local_zone if local_zone && !ENV["RAILS_ENV"].to_s.start_with?("test") && ActiveSupport::TimeZone[local_zone]
    # config.eager_load_paths << Rails.root.join("extras")

    # Development: reload changed code only when no CLI work is running (AgentaroRuntime in
    # config/initializers/runtime.rb). Unloading classes under a running turn or race breaks
    # it (NameError on its own constants). Requests keep being served with the current code;
    # the change is picked up by the first request afterwards. Must run after Rails sets
    # reloader.check in :set_clear_dependencies_hook.
    initializer :defer_reload_while_cli_runs, after: :set_clear_dependencies_hook do |app|
      next unless app.config.enable_reloading
      changed = app.reloader.check
      app.reloader.check = -> { !AgentaroRuntime.busy? && changed.call }
    end
  end
end
