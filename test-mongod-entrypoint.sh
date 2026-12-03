#!/usr/bin/env bash
# Tests a mongod-entrypoint package in the published mongod image: root user creation on the
# first start, access control after it, a restart that keeps the user, and a bad setting.
# Usage: ./test-mongod-entrypoint.sh <arch>   (needs packages/<arch>/mongod-entrypoint-*.apk)
# Writes test-results/summary.tsv.
set -euo pipefail

MONGOD="${MONGOD_IMAGE:-ghcr.io/jaturu/mongod:8.0}"
MONGOSH="${MONGOSH_IMAGE:-ghcr.io/jaturu/mongosh:2.14}"

arch="$1"
cd "$(dirname "$0")"
mkdir -p test-results work-entrypoint
: > test-results/summary.tsv
tar -xzf "$(ls packages/"$arch"/mongod-entrypoint-[0-9]*.apk)" -C work-entrypoint usr/bin/mongod-entrypoint 2>/dev/null
bin="$PWD/work-entrypoint/usr/bin/mongod-entrypoint"

cid="" vol="entrypoint-test-$$"
cleanup() { [ -z "$cid" ] || docker rm -f "$cid" >/dev/null; docker volume rm -f "$vol" >/dev/null; }
trap cleanup EXIT
start() {
    cid="$(docker run -d -v "$bin":/usr/local/bin/ep:ro -v "$vol":/data/db --entrypoint /usr/local/bin/ep \
        -e MONGO_INITDB_ROOT_USERNAME=admin -e MONGO_INITDB_ROOT_PASSWORD='pass w"rd' "$MONGOD" --bind_ip_all --dbpath /data/db)"
    for _ in $(seq 90); do
        # grep -q would stop reading early, and pipefail would count docker's broken pipe.
        docker logs "$cid" 2>&1 | grep 'Waiting for connections.*27017' >/dev/null && sleep 2 && return 0
        sleep 1
    done
    docker logs "$cid" | tail -20
    return 1
}
url='mongodb://admin:pass%20w%22rd@127.0.0.1:27017/t?authSource=admin'

rc=0 detail=""
check() { # name, command...
    local name="$1"; shift
    if "$@"; then echo "ok: $name"; else echo "FAILED: $name" >&2; rc=1; detail="$detail $name failed."; fi
}
start
check "root user created once" bash -c "[ \"\$(docker logs $cid 2>&1 | grep -c 'created root user')\" = 1 ]"
check "password not logged" bash -c "! docker logs $cid 2>&1 | grep -q 'w\"rd'"
check "write without a user refused" bash -c \
    "docker run --rm --network container:$cid $MONGOSH --quiet mongodb://127.0.0.1:27017/t --eval 'db.x.insertOne({a: 1})' 2>&1 | grep -q 'requires authentication'"
check "write as root" bash -c \
    "[ \"\$(docker run --rm --network container:$cid $MONGOSH --quiet '$url' --eval 'db.x.insertOne({a: 1}); print(db.x.countDocuments())')\" = 1 ]"
# A clean stop, so the journal holds the write.
docker stop -t 30 "$cid" >/dev/null && docker rm "$cid" >/dev/null
start
check "restart keeps the user and data" bash -c \
    "[ \"\$(docker run --rm --network container:$cid $MONGOSH --quiet '$url' --eval 'print(db.x.countDocuments())')\" = 1 ]"
check "no second init" bash -c "! docker logs $cid 2>&1 | grep -q 'creating the root user'"
check "username alone refused" bash -c \
    "docker run --rm -v $bin:/usr/local/bin/ep:ro --entrypoint /usr/local/bin/ep -e MONGO_INITDB_ROOT_USERNAME=admin $MONGOD 2>&1 | grep -q 'set both'"

result="all checks passed"
[ "$rc" = 0 ] || result="failed:$detail"
printf 'entrypoint\tinit, auth, restart and settings in the mongod image\t%s\t%s\n' "$arch" "$result" \
    >> test-results/summary.tsv
exit "$rc"
