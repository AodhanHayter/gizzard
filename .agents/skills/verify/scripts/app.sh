#!/usr/bin/env bash
# A fresh `mix phx.new` application with Gizzard installed from a package in `deps/`, as a person installs it. It is
# made under the system's temporary directory, where nothing of this repository's `node_modules` can reach it. It has
# no database. Usage: .agents/skills/verify/scripts/app.sh new [--ssr] | start | stop | dir
set -euo pipefail

cd "$(git rev-parse --show-toplevel)/gizzard"
root=$(pwd -P)
mkdir -p tmp/verify
current() { cat tmp/verify/app.dir 2>/dev/null || { echo "app: run 'app.sh new' first" >&2; exit 1; }; }

case "${1:-}" in
  new)
    ssr=${2:-}
    parent=$(cd "$(mktemp -d)" && pwd -P)
    echo "app: making $parent/my_app (a few minutes; log in tmp/verify/app.log)"
    devenv shell -- bash -c '
      set -euo pipefail
      root=$1 parent=$2 ssr=$3
      export MIX_ARCHIVES="$root/tmp/mix_archives"
      npm run build
      mix local.hex --force --if-missing
      [ -d "$MIX_ARCHIVES/phx_new-1.8.19" ] || mix archive.install hex phx_new 1.8.19 --force
      [ -d "$MIX_ARCHIVES/igniter_new-0.5.35" ] || mix archive.install hex igniter_new 0.5.35 --force
      cd "$parent"
      mix phx.new my_app --no-version-check --no-install --no-ecto
      package="$parent/my_app/deps/gizzard"
      mkdir -p "$package/priv"
      cp -R "$root/priv/static" "$package/priv/"
      cp -R "$root/lib" "$root/mix.exs" "$root/package.json" "$root/.formatter.exs" "$root/usage-rules.md" \
        "$root/usage-rules" "$package/"
      cd my_app
      mix igniter.install gizzard@path:deps/gizzard --yes $ssr
    ' _ "$root" "$parent" "$ssr" >tmp/verify/app.log 2>&1 || {
      echo "app: failed. See tmp/verify/app.log" >&2
      tail -20 tmp/verify/app.log >&2
      exit 1
    }
    echo "$parent/my_app" >tmp/verify/app.dir
    echo "app: $parent/my_app"
    ;;
  start)
    app=$(current)
    if [ -n "$(lsof -ti tcp:4000 -sTCP:LISTEN || true)$(lsof -ti tcp:5173 -sTCP:LISTEN || true)" ]; then
      echo "app: port 4000 or 5173 is in use. If it is not this script's server, leave it." >&2
      exit 1
    fi
    nohup devenv shell -- bash -c 'cd "$1" && exec mix phx.server' _ "$app" >tmp/verify/app-server.log 2>&1 &
    for _ in $(seq 1 180); do
      if curl -fs -o /dev/null http://localhost:5173/@vite/client; then
        lsof -ti tcp:4000 -sTCP:LISTEN >tmp/verify/app.pid
        echo "app: ready at http://localhost:4000 (pid $(cat tmp/verify/app.pid))"
        exit 0
      fi
      sleep 1
    done
    echo "app: did not start. See tmp/verify/app-server.log" >&2
    exit 1
    ;;
  stop)
    pid=$(cat tmp/verify/app.pid 2>/dev/null || true)
    if [ -n "$pid" ] && [ "$(lsof -ti tcp:4000 -sTCP:LISTEN || true)" = "$pid" ]; then
      kill "$pid"
      echo "app: stopped pid $pid"
    else
      echo "app: nothing of this script's to stop"
    fi
    rm -f tmp/verify/app.pid
    ;;
  dir) current ;;
  *)
    echo "usage: app.sh new [--ssr] | start | stop | dir" >&2
    exit 2
    ;;
esac
