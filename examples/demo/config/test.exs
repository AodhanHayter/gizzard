import Config

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :demo, DemoWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "eflBpYe7orfPSkbfpstu9uJBgKSH05eniuY4hjM7KOhyuLVODuiaQrh13KalnuKY",
  server: false,
  # region: test_assets
  # The layout links the development server's files, so a test run needs no built assets. The server is off, so
  # the watcher does not run.
  watchers: [vite: {PhoenixVite.Npm, :run, [:vite, ~w(dev)]}]

# endregion

config :demo, crowd: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true
