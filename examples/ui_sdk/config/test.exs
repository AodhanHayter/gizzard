import Config

config :ui_kit, UiKitWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  server: false,
  # The layout links the development server's files, so a test run needs no built assets.
  watchers: [vite: {PhoenixVite.Npm, :run, [:vite, ~w(dev)]}]

config :logger, level: :warning
