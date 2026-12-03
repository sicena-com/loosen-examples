#!/usr/bin/env bash
# The tests. prod/bin/deploy.py runs them on the commit, in a clean clone, before it creates the tag. By hand:
#   deploy loosen-examples prod --tests      (deploy gives the inputs deploy/build.sh needs, in $DEPLOY_INPUTS)
#
# 1. Syntax, gofmt, go vet, go test.
# 2. The local examples as the README runs them (./serve.sh --with-server, unlicensed) and test/smoke.mjs against them.
# 3. The release deploy/build.sh builds, with deploy/remote-setup.sh and its three services in a Debian container
#    (test/ct.sh), and test/smoke.mjs against it as the hosted demo (licensed, loosend only through api/).
#
# No secrets: the only values taken from config/prod.env are public by design (the licence of the demo, bound to its host
# and to localhost, and the fixed admin key of the examples); the health token is made up here.
# Needs go, node and npm, python3, docker, rsync, openssl, and Internet (npm, Chromium, loosend from loosen.sicena.com).
set -euo pipefail
ENV_NAME="${1:?environment}"
[ "$ENV_NAME" = "prod" ] || { echo "unknown environment: $ENV_NAME" >&2; exit 1; }
cd "$(dirname "${BASH_SOURCE[0]}")/.."
: "${DEPLOY_INPUTS:?DEPLOY_INPUTS is missing: run the tests with «deploy loosen-examples prod --tests»}"
export PATH="/usr/local/go/bin:$PATH"
for tool in go node npm npx python3 docker rsync openssl curl; do
  command -v "$tool" >/dev/null || { echo "$tool is missing" >&2; exit 1; }
done

TMP="$(mktemp -d)"
CONTAINER="loosen-examples-test-$$"
cleanup() {
  for pid in "$TMP"/local/.run/*.pid; do [ -f "$pid" ] && kill "$(cat "$pid")" 2>/dev/null || true; done
  docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
  rm -rf "$TMP"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

echo "== Syntax, gofmt, go vet, go test"
for f in *.sh deploy/*.sh scripts/*.sh test/*.sh; do bash -n "$f"; done
for f in assets/*.js config.example.js; do node --check "$f"; done
python3 -c 'compile(open("scripts/static_server.py", "rb").read(), "static_server.py", "exec")'
unformatted="$(gofmt -l cmd scripts)"
[ -z "$unformatted" ] || { echo "gofmt: $unformatted" >&2; exit 1; }
grep -qF "image: ghcr.io/sicena-com/loosend:$(cat LOOSEND_VERSION)" docker-compose.yml \
  || { echo "docker-compose.yml does not run the loosend of LOOSEND_VERSION" >&2; exit 1; }
go vet ./...
go test ./...

echo "== Playwright"
npm ci --prefix test --no-audit --no-fund
(cd test && npx --no-install playwright install chromium)

free_ports() { python3 -c 'import socket
s=[socket.socket() for _ in range(4)]
for x in s: x.bind(("127.0.0.1", 0))
print(*(x.getsockname()[1] for x in s))'; }
read -r PAGE_PORT SHOP_PORT LOOSEND_PORT HOSTED_PORT <<<"$(free_ports)"

echo "== The local examples: ./serve.sh --with-server (unlicensed) and the smoke test"
# a copy of the tracked files: serve.sh writes config.js, .bin/ and .run/, and a work folder keeps its own
mkdir "$TMP/local"
git ls-files -z | rsync -a --from0 --files-from=- ./ "$TMP/local/"
sed -e "s#localhost:8130#localhost:$LOOSEND_PORT#g" -e "s#localhost:8124#localhost:$SHOP_PORT#g" config.example.js > "$TMP/local/config.js"
DETACH=1 LOOSEND_MODE=binary PORT="$PAGE_PORT" SHOP_PORT="$SHOP_PORT" LOOSEND_PORT="$LOOSEND_PORT" "$TMP/local/serve.sh" --with-server
BASE="http://localhost:$PAGE_PORT" SHOP="http://localhost:$SHOP_PORT" LOOSEND="http://localhost:$LOOSEND_PORT" node test/smoke.mjs

echo "== The release of deploy/build.sh, served as the hosted demo"
mkdir "$TMP/release"
HEALTH_TOKEN="$(openssl rand -hex 16)"
{
  grep -E '^(LOOSEN_LICENCE|LOOSEND_ADMIN_KEY)=' config/prod.env
  echo "LOOSEND_ALLOWED_ORIGINS=http://localhost:$HOSTED_PORT"
  echo "FRONT_ADDR=0.0.0.0:8081"
  echo "HEALTH_TOKEN=$HEALTH_TOKEN"
} > "$TMP/release/.env"
deploy/build.sh "$TMP/release" "$ENV_NAME"
chmod -R a+rX "$TMP/release"
docker build -q -t loosen-examples-test - < test/Dockerfile >/dev/null
docker run -d --name "$CONTAINER" --platform linux/amd64 -p "127.0.0.1:$HOSTED_PORT:8081" \
  -v "$TMP/release:/release:ro" -v "$PWD/test/ct.sh:/ct.sh:ro" loosen-examples-test bash /ct.sh >/dev/null
healthy() { curl -fsS -o /dev/null -H "X-Health-Token: $HEALTH_TOKEN" "http://localhost:$HOSTED_PORT/health" 2>/dev/null; }
for _ in $(seq 1 150); do healthy && break; sleep 0.2; done
healthy || { echo "the release does not pass its /health" >&2; docker logs --tail 40 "$CONTAINER" >&2; exit 1; }
BASE_URL="http://localhost:$HOSTED_PORT" node test/smoke.mjs || { docker logs --tail 40 "$CONTAINER" >&2; exit 1; }
echo "Tests passed"
