#!/usr/bin/env bash
# Builds the mongod images with apko from the published apk repository.
# Usage: ./images.sh <version> test             build both variants for this host and smoke test them
#        ./images.sh <version> publish <image> <tag>...   push both variants, -dev adds its suffix
# REPO overrides the apk repository, a URL or a local directory such as publish.sh's site/.
set -euo pipefail

APKO=cgr.dev/chainguard/apko@sha256:627d5cb31ef831748e2ae3528a0d7760276f823a6efc4f31b3a4cb87223fee73
VARIANTS=("" "-dev")

[ $# -ge 2 ] || { echo "usage: $0 <version> test|publish [<image> <tag>...]" >&2; exit 2; }
version="$1" mode="$2"; shift 2
cd "$(dirname "$0")"
repo="${REPO:-https://jaturu.github.io/mongodb-wolfi}"

rm -rf work-images && mkdir -p work-images
cp mongodb-wolfi.rsa.pub work-images/
mounts=(-v "$PWD/work-images":/work -w /work -e HOME=/work)
if [ -d "$repo" ]; then
    mounts+=(-v "$(realpath "$repo")":/repo:ro)
    repo=/repo
fi
[ -z "${DOCKER_CONFIG:-}" ] || mounts+=(-v "$DOCKER_CONFIG":/docker:ro -e DOCKER_CONFIG=/docker)
apko() { docker run --rm --user "$(id -u):$(id -g)" "${mounts[@]}" "$APKO" "$@"; }

# Each variant's config, with its package versions locked so tests and publishing match.
for v in "${VARIANTS[@]}"; do
    sed -e "s#@VERSION@#$version#" -e "s#@REPO@#$repo#" "images/mongod$v.apko.yaml" > "work-images/mongod$v.yaml"
    apko lock "mongod$v.yaml" --output "mongod$v.lock.json"
done

smoke() {
    local img="$1" cid port=27099
    cid="$(docker run -d -p "127.0.0.1:$port:27017" "$img")"
    trap 'docker rm -f "$cid" >/dev/null' RETURN
    for _ in $(seq 60); do
        docker logs "$cid" 2>&1 | grep -q 'Waiting for connections' && break
        sleep 1
    done
    [ "$(docker inspect -f '{{.Config.User}}' "$img")" = 999 ] || { echo "$img: not running as 999" >&2; return 1; }
    [ -d work-images/venv ] || { python3 -m venv work-images/venv && work-images/venv/bin/pip -q install pymongo==4.10.1; }
    work-images/venv/bin/python - "$port" <<'PY'
import sys, pymongo
c = pymongo.MongoClient(f"mongodb://127.0.0.1:{sys.argv[1]}", serverSelectionTimeoutMS=30000)
assert c.admin.command("ping")["ok"] == 1
c.smoke.t.insert_one({"x": 1})
assert c.smoke.t.find_one({"x": 1})["x"] == 1
print("smoke:", c.server_info()["version"])
PY
}

case "$mode" in
test)
    case "$(uname -m)" in x86_64) arch=x86_64 ;; aarch64|arm64) arch=aarch64 ;; esac
    for v in "${VARIANTS[@]}"; do
        apko build --lockfile "mongod$v.lock.json" --arch "$arch" "mongod$v.yaml" "mongod-test:latest$v" "mongod$v.tar"
        img="$(docker load -i "work-images/mongod$v.tar" | sed -n 's/^Loaded image: //p' | tail -1)"
        echo "testing $img"
        smoke "$img"
        if [ "$v" = -dev ]; then
            docker run --rm --entrypoint sh "$img" -c 'apk --version && id -u'
        fi
    done
    ;;
publish)
    [ $# -ge 2 ] || { echo "publish needs <image> and at least one tag" >&2; exit 2; }
    image="$1"; shift
    for v in "${VARIANTS[@]}"; do
        refs=()
        for t in "$@"; do refs+=("$image:$t$v"); done
        mkdir -p "work-images/sbom$v"
        apko publish --lockfile "mongod$v.lock.json" --sbom-path "sbom$v" --image-refs "refs$v.txt" \
            "mongod$v.yaml" "${refs[@]}"
        cat "work-images/refs$v.txt"
    done
    ;;
*) echo "unknown mode: $mode" >&2; exit 2 ;;
esac
