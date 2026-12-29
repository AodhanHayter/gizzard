#!/bin/sh
# The commands that the guides show. Not meant to be run as a whole.

# region: install
mix archive.install hex igniter_new
mix igniter.install gizzard --ssr
# endregion

# region: try
git clone https://github.com/AodhanHayter/gizzard.git
cd gizzard
(cd gizzard && mix deps.get)
npm ci
npm run build
cd examples/demo
mix setup
mix phx.server
# endregion

# region: install_without_ssr
mix igniter.install gizzard
# endregion

# region: umbrella
cd apps/my_app_web
ln -s ../../config config
mix igniter.install gizzard --ssr
rm config
# endregion

# region: vite
mix archive.install hex igniter_new
mix igniter.install phoenix_vite
# endregion

# region: tailwind_forms
(cd assets && npm install --save-dev @tailwindcss/forms)
# endregion

# region: by_hand_packages
mix deps.get
(cd assets && npm install --save-dev vite@8 @solidjs/vite-plugin@3 typescript@7)
(cd assets && npm install ../deps/gizzard solid-js@2 @solidjs/web@2)
# endregion

# region: by_hand
mix gizzard.types
mix gizzard.doctor
# endregion

# region: run
mix phx.server
# endregion

# region: doctor
mix gizzard.doctor
mix gizzard.doctor --format json
# endregion

# region: generate
mix gizzard.gen.island price_tag label:string cents:integer note:nullable:string
# endregion

# region: types
mix gizzard.types
mix gizzard.types --check
# endregion

# region: list
mix gizzard.list
mix gizzard.list --json
# endregion

# region: test
mix test
# endregion

# region: ci
mix compile --warnings-as-errors
mix test
npm --prefix assets exec tsc -- -p assets
# endregion

# region: release
MIX_ENV=prod mix compile
(cd assets && MIX_BUILD_PATH="$PWD/../_build/prod" npm exec -- vite build)
MIX_ENV=prod mix release
# endregion

# region: run_release
PHX_SERVER=true PHX_HOST=example.com SECRET_KEY_BASE="$(mix phx.gen.secret)" _build/prod/rel/demo/bin/demo start
# endregion

# region: docker
mix phx.gen.release --docker
docker build -t demo .
# endregion
