#!/usr/bin/env bash
# Read-only. Answers: is the instance on 127.0.0.1:4747 ours, alive, and built from the current sources?
# Usage: .agents/skills/verify/scripts/doctor.sh    (exit 0 = worth driving)
set -uo pipefail

cd "$(git rev-parse --show-toplevel)/gizzard"
bad=0
fail() { echo "FAIL  $1"; echo "      $2"; bad=1; }
ok() { echo "ok    $1"; }

pid=$(cat tmp/verify/server.pid 2>/dev/null || true)
owner=$(lsof -ti tcp:4747 -sTCP:LISTEN || true)

if [ -z "$pid" ]; then
  fail "no instance was launched by this skill" "Run .agents/skills/verify/scripts/launch.sh"
elif ! kill -0 "$pid" 2>/dev/null; then
  fail "the launched server (pid $pid) is gone" "See tmp/verify/server.log, then run launch.sh again"
elif [ "$owner" != "$pid" ]; then
  fail "port 4747 belongs to pid ${owner:-nobody}, not to ours ($pid)" "Do not drive it. Find out what it is before anything else"
else
  ok "our server (pid $pid) owns port 4747"
fi

if [ "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:4747/basic)" = "200" ]; then
  ok "GET /basic is 200"
else
  fail "GET /basic is not 200" "See tmp/verify/server.log"
fi

if [ "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:4747/assets/app.js)" = "200" ]; then
  ok "the browser bundle is served"
else
  fail "GET /assets/app.js is not 200" "The test application was not built. Run stop.sh, then launch.sh"
fi

if curl -s http://127.0.0.1:4747/ssr | grep -q '<solid-island ssr'; then
  ok "GET /ssr is rendered on the server"
else
  fail "GET /ssr is not rendered on the server" "See tmp/verify/server.log for a GZ6 code"
fi

if [ -f tmp/verify/server.rev ] && [ "$(head -1 tmp/verify/server.rev)" = "$(git rev-parse HEAD)" ]; then
  ok "launched from the current commit"
else
  fail "launched from another commit" "Run stop.sh, then launch.sh"
fi

newer=$(find lib assets test/support -type f -newer tmp/verify/server.pid 2>/dev/null | grep -v '/gizzard.gen.ts$' | head -5)
if [ ! -f tmp/verify/server.pid ]; then
  :
elif [ -z "$newer" ]; then
  ok "no source file changed since launch"
else
  fail "sources changed since launch: $(echo "$newer" | tr '\n' ' ')" "The server has no reloader. Run stop.sh, then launch.sh"
fi

exit $bad
