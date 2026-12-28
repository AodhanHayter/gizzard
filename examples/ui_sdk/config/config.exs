import Config

config :gizzard, translate_error: {UiKitWeb.CoreComponents, :translate_error}

config :phoenix_vite, PhoenixVite.Npm,
  assets: [args: [], cd: Path.expand("../assets", __DIR__)],
  vite: [
    args: ~w(exec -- vite),
    cd: Path.expand("../assets", __DIR__),
    env: %{"MIX_BUILD_PATH" => Mix.Project.build_path()}
  ]

config :ui_kit, UiKitWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  # Public: this application is an example, and holds nothing.
  secret_key_base: String.duplicate("example", 10),
  live_view: [signing_salt: "ui-sdk-example"],
  render_errors: [formats: [html: UiKitWeb.ErrorHTML], layout: false],
  pubsub_server: UiKit.PubSub

config :phoenix, :json_library, JSON

import_config "#{config_env()}.exs"
