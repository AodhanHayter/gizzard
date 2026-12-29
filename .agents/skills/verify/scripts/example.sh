#!/usr/bin/env bash
# Serves the example application of `examples/demo` in development, on ports of its own.
# Usage: .agents/skills/verify/scripts/example.sh start | stop
set -euo pipefail

cd "$(git rev-parse --show-toplevel)/gizzard"
mkdir -p tmp/verify
port=4760
vite_port=5176

case "${1:-}" in
  start)
    if [ -n "$(lsof -ti tcp:$port -sTCP:LISTEN || true)$(lsof -ti tcp:$vite_port -sTCP:LISTEN || true)" ]; then
      echo "example: port $port or $vite_port is in use. If it is not this script's server, leave it." >&2
      exit 1
    fi
    devenv shell -- bash -c '
      set -euo pipefail
      [ -d ../node_modules ] || (cd .. && npm ci)
      npm run build
      cd ../examples/demo
      mix deps.get
      mix compile
      mix assets.setup
    ' >tmp/verify/example-build.log 2>&1 || {
      echo "example: the build failed. See tmp/verify/example-build.log" >&2
      exit 1
    }
    PORT=$port VITE_PORT=$vite_port nohup devenv shell -- bash -c 'cd ../examples/demo && exec mix phx.server' \
      >tmp/verify/example.log 2>&1 &
    for _ in $(seq 1 180); do
      if curl -fs -o /dev/null "http://localhost:$vite_port/@vite/client"; then
        lsof -ti tcp:$port -sTCP:LISTEN >tmp/verify/example.pid
        echo "example: ready at http://localhost:$port (pid $(cat tmp/verify/example.pid))"
        exit 0
      fi
      sleep 1
    done
    echo "example: did not start. See tmp/verify/example.log" >&2
    exit 1
    ;;
  stop)
    pid=$(cat tmp/verify/example.pid 2>/dev/null || true)
    if [ -n "$pid" ] && [ "$(lsof -ti tcp:$port -sTCP:LISTEN || true)" = "$pid" ]; then
      kill "$pid"
      echo "example: stopped pid $pid"
    else
      echo "example: nothing of this script's to stop"
    fi
    rm -f tmp/verify/example.pid
    ;;
  *)
    echo "usage: example.sh start | stop" >&2
    exit 2
    ;;
esac
