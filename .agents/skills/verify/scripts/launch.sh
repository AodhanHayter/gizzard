#!/usr/bin/env bash
# Builds Gizzard's JavaScript and its test application, then serves the test application on 127.0.0.1:4747.
# Usage: .agents/skills/verify/scripts/launch.sh
set -euo pipefail

cd "$(git rev-parse --show-toplevel)/gizzard"
mkdir -p tmp/verify

owner=$(lsof -ti tcp:4747 -sTCP:LISTEN || true)
if [ -n "$owner" ]; then
  echo "launch: port 4747 is already in use by pid $owner." >&2
  echo "launch: run doctor.sh. If the instance is not ours, do not drive it and do not stop it:" >&2
  echo "launch: it may be \`mix test.all\` or the user's own server." >&2
  exit 1
fi

# The server has no code reloader: it serves what was compiled and bundled at launch.
devenv shell -- bash -c '
  set -euo pipefail
  [ -d ../node_modules ] || (cd .. && npm ci)
  npm run build
  npm run build:test-app
  mix compile
' >tmp/verify/build.log 2>&1 || {
  echo "launch: the build failed. See tmp/verify/build.log" >&2
  tail -20 tmp/verify/build.log >&2
  exit 1
}

nohup devenv shell -- mix test.server >tmp/verify/server.log 2>&1 &

for _ in $(seq 1 120); do
  if curl -fs -o /dev/null http://127.0.0.1:4747/basic; then
    lsof -ti tcp:4747 -sTCP:LISTEN >tmp/verify/server.pid
    { git rev-parse HEAD; git status --porcelain | wc -l | tr -d ' '; } >tmp/verify/server.rev
    echo "launch: ready at http://127.0.0.1:4747 (pid $(cat tmp/verify/server.pid))"
    exit 0
  fi
  sleep 1
done

echo "launch: the server did not answer on /basic within 120 s. See tmp/verify/server.log" >&2
tail -20 tmp/verify/server.log >&2
exit 1
