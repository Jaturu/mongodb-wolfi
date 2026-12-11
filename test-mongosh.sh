#!/usr/bin/env bash
# Tests a mongosh package: mongosh's own smoke tests, then real use against mongod 8.0.
# Usage: ./test-mongosh.sh <arch>   (needs packages/<arch>/mongosh-*.apk)
# Writes test-results/summary.tsv.
set -euo pipefail

WOLFI=cgr.dev/chainguard/wolfi-base@sha256:3a97cc2ccbb589a53d256882949da5ec51d043b5c832c8ceeea7e48c732a00ee
MONGOD="${MONGOD_IMAGE:-ghcr.io/jaturu/mongod:8.0}"

arch="$1"
cd "$(dirname "$0")"
mkdir -p test-results
: > test-results/summary.tsv
skip="$(awk '/^mongosh_smoke:/{s=1; next} /^[a-z]/{s=0} s && /- test:/{print $3}' tests/mongosh/known-exceptions.yml | paste -sd' ')"

cid="$(docker run -d "$MONGOD")"
trap 'docker rm -f "$cid" >/dev/null' EXIT

rc=0
docker run --rm -i --network "container:$cid" -v "$PWD/packages/$arch":/p:ro -v "$PWD/test-results":/results \
    -e SKIP="$skip" -e ARCH="$arch" "$WOLFI" sh -s <<'EOF' || rc=$?
set -e
# The package's dependencies come from Wolfi. Only the package itself is unsigned here.
apk add -q --no-cache --allow-untrusted /p/mongosh-[0-9]*.apk
mongosh --version

# mongosh --smokeTests exits 1 on any failure. Failures must all be known exceptions.
mongosh --smokeTests > /tmp/smoke.log 2>&1 || true
failed="$(grep -A1 "status: 'failure'" /tmp/smoke.log | sed -n "s/.*name: '\([^']*\)'.*/\1/p" | sort -u)"
total="$(grep -c "status: '" /tmp/smoke.log || true)"
unexpected=""
for t in $failed; do
    case " $SKIP " in *" $t "*) echo "known exception: $t" ;; *) unexpected="$unexpected $t" ;; esac
done
if [ -n "$unexpected" ]; then
    printf 'mongosh\tsmoke tests\t%s\tfailed:%s\n' "$ARCH" "$unexpected" >> /results/summary.tsv
    sed -n '1,200p' /tmp/smoke.log
    exit 1
fi
printf 'mongosh\tsmoke tests\t%s\t%s ran, failures only in known exceptions (%s)\n' "$ARCH" "$total" "${failed:-none}" \
    >> /results/summary.tsv

# Real use against mongod: writes, reads, an index, an aggregation and server status.
for i in $(seq 30); do mongosh --quiet --eval 'db.adminCommand({ping: 1}).ok' >/dev/null 2>&1 && break; sleep 1; done
mongosh --quiet mongodb://127.0.0.1:27017/smoke --eval '
  db.t.drop();
  db.t.insertMany([{x: 1, g: "a"}, {x: 2, g: "a"}, {x: 3, g: "b"}]);
  db.t.createIndex({g: 1});
  const sums = db.t.aggregate([{$group: {_id: "$g", s: {$sum: "$x"}}}, {$sort: {_id: 1}}]).toArray();
  if (JSON.stringify(sums) !== JSON.stringify([{_id: "a", s: 3}, {_id: "b", s: 3}])) throw new Error("aggregation");
  if (db.t.find({g: "a"}).hint({g: 1}).toArray().length !== 2) throw new Error("index");
  print("server", db.version(), "uptime", db.serverStatus().uptime >= 0);'
printf 'mongosh\tagainst mongod 8.0\t%s\tinsert, index, aggregate and serverStatus passed\n' "$ARCH" >> /results/summary.tsv
EOF
exit "$rc"
