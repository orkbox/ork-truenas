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
echo "smoke test passed"
