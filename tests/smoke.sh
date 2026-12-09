#!/bin/bash
# Smoke test of the image: starts it on an empty /data, logs in through nginx, checks the
# knowledgebase, the uid and the tools the chats need. Usage: tests/smoke.sh IMAGE
set -euo pipefail
IMAGE="${1:?usage: smoke.sh IMAGE}"
PW="smoke-test-password-$RANDOM$RANDOM"
DATA="$(mktemp -d)"; sudo chown 568:568 "$DATA" 2>/dev/null || chmod 777 "$DATA"
NAME="ork-smoke-$$"
cleanup() { docker logs "$NAME" 2>&1 | tail -40 || true; docker rm -f "$NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT

docker run -d --name "$NAME" -p 18080:8080 -v "$DATA:/data" -e ORK_ADMIN_PASSWORD="$PW" "$IMAGE" >/dev/null

for _ in $(seq 60); do
  [ "$(docker inspect -f '{{.State.Health.Status}}' "$NAME")" = healthy ] && break
  sleep 2
done
[ "$(docker inspect -f '{{.State.Health.Status}}' "$NAME")" = healthy ] || { echo "not healthy"; exit 1; }

fail() { echo "FAIL: $*"; exit 1; }
curl -fsS http://127.0.0.1:18080/api/info | grep -q '"name": "ork"' || fail "api/info"
hdr="$(curl -fsS -D - -o /dev/null -H 'Content-Type: application/json' \
       -d "{\"username\":\"admin\",\"password\":\"$PW\"}" http://127.0.0.1:18080/api/auth/login)"
grep -qi '^set-cookie: ork_sess=' <<<"$hdr" || fail "login"
grep -qi '^set-cookie:.*; secure' <<<"$hdr" && fail "cookie still Secure over plain HTTP"
cookie="$(grep -i '^set-cookie: ork_sess=' <<<"$hdr" | sed 's/^[^:]*: //; s/;.*//')"
curl -fsS -o /dev/null -b "$cookie" http://127.0.0.1:18080/kb/ || fail "knowledgebase"
curl -fsS -b "$cookie" http://127.0.0.1:18080/api/auth/me | grep -q '"username": "admin"' || fail "session"
[ "$(docker exec "$NAME" id -u)" = 568 ] || fail "uid"
docker exec "$NAME" sh -c 'tmux -V && ttyd --version && git --version' >/dev/null || fail "tools"
# What the installation offers (Ork >= 0.1.1: features by root helper / systemd)
docker logs "$NAME" 2>&1 | grep -q 'runs as ork without root, chats too; no systemd: no project apps' \
  || fail "startup log: run label"
docker logs "$NAME" 2>&1 | grep -q 'runs as root' && fail "startup log still says 'runs as root'"
docker logs "$NAME" 2>&1 | grep -q 'Update check failed' && fail "startup log: 'Update check failed'"
KB=/data/knowledgebase/ork
docker exec "$NAME" test -f "$KB/how-to.md" || fail "KB page ork/how-to missing"
docker exec "$NAME" grep -q 'Run a project as root' "$KB/how-to.md" && fail "KB ork/how-to offers 'Run a project as root'"
docker exec "$NAME" grep -q 'appctl.py install' "$KB/how-to.md" && fail "KB ork/how-to mentions 'appctl.py install'"
docker exec "$NAME" grep -rl --include='*.md' '<!--' "$KB" && fail "KB pages with '<!--' markers left (above)"
curl -fsS -b "$cookie" http://127.0.0.1:18080/api/info | grep -q '"version": "'"$(docker exec "$NAME" cat /opt/ork/VERSION)"'"' \
  || fail "version"

docker exec "$NAME" sh -c 'command -v systemd-run systemctl' | grep -q /usr/local/bin || fail "stand-ins"

# A harness install (provision.py runs it through systemd-run --scope)
curl -fsS -o /dev/null -b "$cookie" -X POST http://127.0.0.1:18080/api/harnesses/claude/install || fail "install request"
for _ in $(seq 150); do
  docker exec "$NAME" grep -q '^# exit code' /data/logs/harness-claude.log 2>/dev/null && break
  sleep 2
done
docker exec "$NAME" tail -n 15 /data/logs/harness-claude.log
docker exec "$NAME" grep -q '^# exit code 0$' /data/logs/harness-claude.log || fail "Claude Code install"

# A project and its chat (ork-chat.sh runs the harness through systemd-run --scope, inside tmux)
slug="$(curl -fsS -b "$cookie" -H 'Content-Type: application/json' -d '{"name":"smoke","harness":"claude"}' \
        http://127.0.0.1:18080/api/projects | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')" \
  || fail "create project"
curl -fsS -o /dev/null -b "$cookie" -H 'Content-Type: application/json' -d '{}' \
  "http://127.0.0.1:18080/api/projects/$slug/terminal" || fail "start chat"
# ttyd starts the session only when a browser connects: open it the same way ttyd does
docker exec "$NAME" tmux -L ork -f /opt/ork/tmux.conf new-session -d -s "ork-$slug" -c "/data/uploads/$slug" \
  /opt/ork/ork-chat.sh "$slug" "/data/uploads/$slug" "/data/run/chats/$slug.env" || fail "chat session"
for _ in $(seq 30); do
  docker exec "$NAME" pgrep -x claude >/dev/null && break
  sleep 1
done
sleep 3
docker exec "$NAME" ps -eo user,args | grep -E 'ork-chat|claude' | grep -v grep | sed 's/^/  /'
docker exec "$NAME" tmux -L ork capture-pane -p -t "=ork-$slug:" | grep -v '^\s*$' | head -15 | sed 's/^/  | /'
docker exec "$NAME" pgrep -x claude >/dev/null || fail "Claude Code not running in the chat"
echo "update check: $(docker exec "$NAME" cat /data/logs/update-check.json 2>/dev/null || echo '(none yet)')"
docker logs "$NAME" 2>&1 | grep -q 'Update check failed' && fail "'Update check failed' in the log"
echo "smoke test passed"
