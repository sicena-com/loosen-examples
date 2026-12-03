#!/usr/bin/env bash
# Inside the container of deploy/test.sh: installs the release mounted at /release as prod/bin/deploy.py would, runs
# deploy/remote-setup.sh, and starts the three services with the commands and settings of the units in deploy/.
set -euo pipefail
BASE=/opt/loosen-examples
mkdir -p "$BASE/releases"
cp -R /release "$BASE/releases/test"
ln -s releases/test "$BASE/current"
cd "$BASE/current"
bash deploy/remote-setup.sh "$BASE/releases/test"
set -a; . ./.env; set +a
as_service() { setpriv --reuid=loosen-examples --regid=loosen-examples --clear-groups "$@"; }
LOOSEND_ADDR=127.0.0.1:8130 LOOSEND_TRUST_PROXY=true LOOSEND_DATA_DIR="$BASE/shared/loosend-data" as_service "$BASE/current/bin/loosend" &
as_service "$BASE/current/deploy/start-post.sh"
as_service "$BASE/current/bin/shop" -addr 127.0.0.1:8124 -root "$BASE/current/www" &
exec setpriv --reuid=loosen-examples --regid=loosen-examples --clear-groups \
  "$BASE/current/bin/front" -addr "0.0.0.0:$FRONT_PORT" -root "$BASE/current/www" -loosend http://127.0.0.1:8130 -shop http://127.0.0.1:8124 -hops 1
