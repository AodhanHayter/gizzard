# Deployment

## Build a release

Vite builds the browser bundle, and with server rendering the server bundle, `priv/ssr/server.mjs`. Build them
before `mix release`, which packs whatever `priv/` holds, old or missing bundles included.

<!-- code: ../examples/demo/commands.sh#release -->
```sh
MIX_ENV=prod mix compile
(cd assets && MIX_BUILD_PATH="$PWD/../_build/prod" npm exec -- vite build)
MIX_ENV=prod mix release
```
<!-- /code -->

`mix assets.deploy` is for a build that has no `config/runtime.exs` yet, such as a Dockerfile: it runs that file,
and `phoenix_vite` makes it read the manifest that the command builds. The second line above avoids it.

The machine that runs the release needs Node 24 or later on `PATH` if it renders on the server.
[Getting started](getting-started.md#versions) has the other versions.

<!-- code: ../examples/demo/commands.sh#run_release -->
```sh
PHX_SERVER=true PHX_HOST=example.com SECRET_KEY_BASE="$(mix phx.gen.secret)" _build/prod/rel/demo/bin/demo start
```
<!-- /code -->

The pages name their assets as `https://your-host/...`, from `url:` in `config/runtime.exs`. Behind TLS that is
right. A release tried on a laptop without TLS loads no JavaScript.

`mix phx.digest` must not touch what Vite built, or the app loads twice: the installer takes it out of
`assets.deploy`.

## Docker

The Dockerfile that `mix phx.gen.release --docker` writes cannot build an application with Vite: it has no Node, and
it runs `npm install` and `mix compile` before it copies `assets/`. Write the file and then change it to this:

<!-- code: ../examples/demo/commands.sh#docker -->
```sh
mix phx.gen.release --docker
docker build -t demo .
```
<!-- /code -->

<!-- code: ../examples/demo/Dockerfile -->
```dockerfile
# The Dockerfile that `mix phx.gen.release --docker` writes, with what Vite and server rendering need: Node, and
# `assets/` copied before the steps that read it. This application names Gizzard by its path in this repository,
# which a build context of its own cannot reach: an application with Gizzard from Hex builds with it as it is.

ARG ELIXIR_VERSION=1.20.5
ARG OTP_VERSION=28.5.0.10
ARG DEBIAN_VERSION=trixie-20261218-slim

ARG BUILDER_IMAGE="docker.io/hexpm/elixir:${ELIXIR_VERSION}-erlang-${OTP_VERSION}-debian-${DEBIAN_VERSION}"
ARG RUNNER_IMAGE="docker.io/debian:${DEBIAN_VERSION}"
ARG NODE_IMAGE="docker.io/node:24-trixie-slim"

FROM ${NODE_IMAGE} AS node

FROM ${BUILDER_IMAGE} AS builder

# Node and npm build the assets with Vite.
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm

RUN apt-get update \
  && apt-get install -y --no-install-recommends build-essential git \
  && rm -rf /var/lib/apt/lists/*

WORKDIR /app

RUN mix local.hex --force \
  && mix local.rebar --force

ENV MIX_ENV="prod"

COPY mix.exs mix.lock ./
RUN mix deps.get --only $MIX_ENV
RUN mkdir config

COPY config/config.exs config/${MIX_ENV}.exs config/
RUN mix deps.compile

COPY priv priv
COPY lib lib

# Before `mix compile`, which reads assets/, and before `mix assets.setup`, which installs the npm packages there.
COPY assets assets
RUN mix assets.setup

RUN mix compile

# Before config/runtime.exs is copied: it reads the manifest that this builds.
RUN mix assets.deploy

COPY config/runtime.exs config/

COPY rel rel
RUN mix release

FROM ${RUNNER_IMAGE} AS final

RUN apt-get update \
  && apt-get install -y --no-install-recommends libstdc++6 openssl libncurses6 locales ca-certificates \
  && rm -rf /var/lib/apt/lists/*

RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen \
  && locale-gen

ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

# Node runs the server bundle, with `Gizzard.SSR.Node`. Nothing else of the build is needed.
COPY --from=node /usr/local/bin/node /usr/local/bin/node

WORKDIR "/app"
RUN chown nobody /app

ENV MIX_ENV="prod"

COPY --from=builder --chown=nobody:root /app/_build/${MIX_ENV}/rel/demo ./

USER nobody

CMD ["/app/bin/server"]
```
<!-- /code -->

Without server rendering, the last stage needs no Node. `mix gizzard.doctor` checks the order and Node.

## A strict Content-Security-Policy

Server rendering writes inline scripts. If your policy does not allow them, give the plug the conn assign that
holds the request's nonce:

<!-- code: ../examples/demo/lib/demo_web/router.ex#csp -->
```elixir
pipeline :browser do
  plug :accepts, ["html"]
  plug :fetch_session
  plug :fetch_live_flash
  plug :put_root_layout, html: {DemoWeb.Layouts, :root}
  plug :protect_from_forgery
  plug :put_secure_browser_headers
  plug :put_content_security_policy
  # Last, so that the nonce is assigned. It puts it on the scripts of server rendering.
  plug Gizzard.SSR, nonce: :csp_nonce
end

# A strict policy: only scripts with this request's nonce run, and what they import.
defp put_content_security_policy(conn, _opts) do
  nonce = 16 |> :crypto.strong_rand_bytes() |> Base.encode64(padding: false)

  conn
  |> assign(:csp_nonce, nonce)
  |> put_resp_header(
    "content-security-policy",
    "script-src 'nonce-#{nonce}'; object-src 'none'; base-uri 'self'; frame-ancestors 'self'"
  )
end
```
<!-- /code -->

and put the nonce in the root layout, on your script tags and where Vite reads it for the tags that it adds:

<!-- code: ../examples/demo/lib/demo_web/components/layouts/root.html.heex#csp_layout -->
```heex
<%!-- Vite reads the nonce here for the tags that it adds. --%>
<meta property="csp-nonce" nonce={@conn.assigns[:csp_nonce]} />
<.live_title default="Demo" suffix=" · Gizzard">{assigns[:page_title]}</.live_title>
<PhoenixVite.Components.assets
  names={["js/app.js", "css/app.css"]}
  manifest={{:demo, "priv/static/.vite/manifest.json"}}
  dev_server={PhoenixVite.Components.has_vite_watcher?(DemoWeb.Endpoint)}
  to_url={fn p -> static_url(@conn, p) end}
  nonce={@conn.assigns[:csp_nonce]}
/>
```
<!-- /code -->

The `csp-nonce` meta tag is needed as well as the nonce on the scripts: without it, the browser refuses the preload
links that Vite adds. A missing nonce sends the page without server rendering, and logs `GZ610`.
