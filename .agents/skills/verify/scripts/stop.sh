#!/usr/bin/env bash
# Stops the server that launch.sh started, and nothing else. Evidence under tmp/verify/ is kept.
# Usage: .agents/skills/verify/scripts/stop.sh
set -uo pipefail

cd "$(git rev-parse --show-toplevel)/gizzard"

pid=$(cat tmp/verify/server.pid 2>/dev/null || true)
if [ -z "$pid" ]; then
  echo "stop: nothing was launched by this skill"
  exit 0
fi

owner=$(lsof -ti tcp:4747 -sTCP:LISTEN || true)
if [ "$owner" = "$pid" ]; then
  kill "$pid"
  for _ in $(seq 1 20); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.5
  done
  echo "stop: stopped pid $pid"
else
  echo "stop: pid $pid no longer owns port 4747 (owner: ${owner:-nobody}). Nothing was killed."
fi

rm -f tmp/verify/server.pid tmp/verify/server.rev
