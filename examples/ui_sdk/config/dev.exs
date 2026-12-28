import Config

# The browser tests move both servers.
port = String.to_integer(System.get_env("PORT", "4000"))
vite_port = String.to_integer(System.get_env("VITE_PORT", "5173"))

config :gizzard, ssr: {Gizzard.SSR.Vite, url: "http://localhost:#{vite_port}"}

config :ui_kit, UiKitWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: port],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  watchers: [vite: {PhoenixVite.Npm, :run, [:vite, ~w(dev)]}],
  static_url: [host: "localhost", port: vite_port],
  reloadable_compilers: [:phoenix_live_view, :elixir, :app, :gizzard],
  live_reload: [patterns: [~r"lib/ui_kit_web/.*\.(ex|heex)$"E]]

config :logger, :default_formatter, format: "[$level] $message\n"
config :phoenix, :plug_init_mode, :runtime
