import Config

# This repository only. Applications that use Gizzard configure Phoenix themselves.
config :phoenix, :json_library, JSON

if config_env() == :test do
  config :logger, level: :warning
  config :gizzard, ash_domains: [Gizzard.TestApp.Domain]
  config :ash, default_string_length_count: :codepoints
end
