# The Dockerfile that `mix phx.gen.release --docker` writes, with what Vite and server rendering need: Node, and
# `assets/` copied before the steps that read it. This application names Gizzard by its path in this repository,
# which a build context of its own cannot reach: an application with {:gizzard, "~> 0.1"} builds with it as it is.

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
