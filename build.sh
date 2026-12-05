#!/usr/bin/env bash
# Builds an apk with melange, exactly as CI does, and records its hashes.
# Usage: ./build.sh [--clean] [--verify SHA256SUMS] [--package mongod-<version>|mongosh|mongod-entrypoint] [x86_64|aarch64]
#        ./build.sh --inputs DIR --at COMMIT [--verify SHA256SUMS] [x86_64|aarch64]
# --inputs builds mongod offline from a pulled inputs archive, with the recipe as of COMMIT.
# Bazel caches persist in .cache/melange so a rerun resumes. --clean builds without them.
# SHA256SUMS in packages/<arch>/ describes the package built last.
set -euo pipefail

MELANGE=cgr.dev/chainguard/melange@sha256:5bfe28fbe3770bdf4c9a953f670f6afa08fbb07f1597a70c255b765e97a60299

verify=""
arch=""
clean=""
pkg=mongod-8.0
inputs=""
at=""
while [ $# -gt 0 ]; do
    case "$1" in
        --clean) clean=1; shift ;;
        --verify) verify="$(realpath "$2")"; shift 2 ;;
        --package) pkg="$2"; shift 2 ;;
        --inputs) inputs="$(realpath "$2")"; shift 2 ;;
        --at) at="$2"; shift 2 ;;
        x86_64|aarch64) arch="$1"; shift ;;
        *) echo "usage: $0 [--clean] [--verify SHA256SUMS] [--package NAME] [--inputs DIR --at COMMIT] [x86_64|aarch64]" >&2; exit 2 ;;
    esac
done
case "${arch:-$(uname -m)}" in
    x86_64|amd64) arch=x86_64 ;;
    aarch64|arm64) arch=aarch64 ;;
    *) echo "unsupported architecture: ${arch:-$(uname -m)}" >&2; exit 2 ;;
esac
# The file whose hash is recorded next to the data hash.
case "$pkg" in
    mongod-[0-9]*) main=usr/bin/mongod ;;
    mongosh) main=usr/lib/mongosh/bin/mongosh.js ;;
    mongod-entrypoint) main=usr/bin/mongod-entrypoint ;;
    *) echo "unknown package: $pkg" >&2; exit 2 ;;
esac

cd "$(dirname "$0")"

# A local key is enough to build. Released packages are signed with the project key, and
# the signature is the one part a rebuild cannot reproduce, so it is never compared.
[ -f melange.rsa ] || docker run --rm -v "$PWD":/work -w /work "$MELANGE" keygen

# Created here so it stays writable after melange, which runs as root, writes into it.
mkdir -p "packages/$arch"
[ -w "packages/$arch" ] || { echo "packages/$arch is not writable, remove it and rerun" >&2; exit 1; }

mkdir -p .cache
cache=".cache/melange"
[ -z "$clean" ] || cache="$(mktemp -d -p .cache clean.XXXXXX)"
mkdir -p "$cache"

srcdir=()
[ ! -d "$pkg" ] || srcdir=(--source-dir "$pkg")
printf 'MONGO_JOBS=%s\n' "${MONGO_JOBS:-12}" > .build.env
if [ -z "$inputs" ]; then
    docker run --rm --privileged -v "$PWD":/work -w /work "$MELANGE" build "$pkg.yaml" \
        --arch "$arch" --signing-key melange.rsa "${srcdir[@]}" --out-dir packages \
        --env-file .build.env --cache-dir "/work/$cache" --runner bubblewrap
else
    [[ "$pkg" == mongod-[0-9]* ]] && [ -n "$at" ] || { echo "--inputs needs --at COMMIT and builds a mongod package" >&2; exit 2; }
    command -v zstd >/dev/null || { echo "--inputs needs zstd" >&2; exit 1; }
    (cd "$inputs" && sha256sum -c --quiet SHA256SUMS)
    # The recipe as of COMMIT, with the archive as its only package repository and cache.
    work="$(mktemp -d -p .cache inputs.XXXXXX)"
    echo "work directory: $work"
    git archive "$at" "$pkg.yaml" "$pkg" | tar -x -C "$work"
    cp melange.rsa melange.rsa.pub .build.env "$work/"
    mkdir -p "$work/repo/$arch" "$work/cache" "$work/packages/$arch"
    cp "$inputs"/apks/*.apk "$work/repo/$arch/"
    mapfile -t apks < <(cd "$work" && ls "repo/$arch"/*.apk)
    docker run --rm -v "$PWD/$work":/work -w /work "$MELANGE" index --arch "$arch" \
        --signing-key melange.rsa -o "repo/$arch/APKINDEX.tar.gz" "${apks[@]}"
    sed -i -e 's|https://packages.wolfi.dev/os/wolfi-signing.rsa.pub|/work/melange.rsa.pub|' \
        -e 's|https://packages.wolfi.dev/os$|/work/repo|' "$work/$pkg.yaml"
    # melange's fetch takes a source from the cache when it is named by its sha256.
    for f in "$inputs"/sources/*; do cp "$f" "$work/cache/sha256:$(sha256sum "$f" | cut -d' ' -f1)"; done
    zstd -dc "$inputs/bazel-repo.tar.zst" | tar -x -C "$work/cache"
    # Bazel's git dependencies are cloned from the archive's bare repositories instead.
    : > "$work/cache/gitconfig"
    if [ -f "$inputs/git-repos.tar.zst" ]; then
        zstd -dc "$inputs/git-repos.tar.zst" | tar -x -C "$work/cache"
        (cd "$work/cache" && find git -name '*.git' -type d -prune) | while read -r d; do
            u="${d#git/}"
            printf '[url "file:///var/cache/melange/%s"]\n\tinsteadOf = https://%s\n' "$d" "${u%.git}"
        done >> "$work/cache/gitconfig"
    fi
    echo "GIT_CONFIG_GLOBAL=/var/cache/melange/gitconfig" >> "$work/.build.env"
    # Bazel runs pip with a fixed environment, but pip still reads /etc/pip.conf. The step goes
    # after the fetches, since the SBOM numbers sources by step.
    if [ -d "$inputs/wheels" ]; then
        cp -r "$inputs/wheels" "$work/cache/wheels"
        awk '!d && /^  - name: Fetch Bazel dependencies$/ {d=1
            print "  - runs: printf \"[global]\\nno-index = true\\nfind-links = /var/cache/melange/wheels\\n\" > /etc/pip.conf"}
            1; END {exit !d}' "$work/$pkg.yaml" > "$work/recipe" && mv "$work/recipe" "$work/$pkg.yaml"
    fi
    # No network, so anything missing from the archive fails the build.
    docker run --rm --privileged --network none -v "$PWD/$work":/work -w /work "$MELANGE" build "$pkg.yaml" \
        --arch "$arch" --signing-key melange.rsa "${srcdir[@]}" --out-dir packages \
        --env-file .build.env --cache-dir /work/cache --runner bubblewrap \
        --git-commit "$(git rev-parse "$at")"
    rm -f "packages/$arch/$pkg"-[0-9]*.apk
    cp "$work/packages/$arch/$pkg"-[0-9]*.apk "packages/$arch/"
fi
rm -f .build.env

out="packages/$arch"
cp melange.rsa.pub "$out/"
apk="$(ls "$out/$pkg"-[0-9]*.apk)"
# Entries carry the architecture, since both architectures' packages share a file name.
name="$arch/$(basename "$apk")"
datahash="$(tar -xzOf "$apk" .PKGINFO 2>/dev/null | sed -n 's/^datahash = //p')"
mainhash="$(tar -xzOf "$apk" "$main" 2>/dev/null | sha256sum | cut -d' ' -f1)"
{
    echo "$datahash  $name:data"
    echo "$mainhash  $name:$main"
    echo "$(sha256sum "$apk" | cut -d' ' -f1)  $name"
} > "$out/SHA256SUMS"
cat "$out/SHA256SUMS"

if [ -n "$verify" ]; then
    # The data section and the main file must match. The whole apk includes the signature.
    fail=0
    for entry in "$name:data" "$name:$main"; do
        want="$(awk -v e="$entry" '$2 == e {print $1}' "$verify")"
        got="$(awk -v e="$entry" '$2 == e {print $1}' "$out/SHA256SUMS")"
        if [ -z "$want" ]; then
            echo "verify: $entry not listed in $verify" >&2; fail=1
        elif [ "$want" = "$got" ]; then
            echo "verify: $entry matches"
        else
            echo "verify: $entry differs, published $want, built $got" >&2; fail=1
        fi
    done
    exit "$fail"
fi
