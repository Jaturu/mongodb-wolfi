#!/usr/bin/env bash
# Collects everything a mongod build downloaded, so the release can be rebuilt after upstream moves.
# Usage: ./inputs.sh <arch> <build log> <cache dir>
# Writes inputs/<arch>/: build-packages.txt, apks/ (Wolfi signed, exact versions),
# bazel-repo.tar.zst (Bazel repository cache), git-repos.tar.zst (Bazel's git dependencies)
# and sources/ (source tarball and Bazel binary).
set -euo pipefail

[ $# -eq 3 ] || { echo "usage: $0 <arch> <build log> <cache dir>" >&2; exit 2; }
arch="$1" log="$2" cache="$3"
out="inputs/$arch"
rm -rf "$out" && mkdir -p "$out/apks" "$out/sources"

# melange logs every package it installs into the build environment.
sed -n 's/.* INFO installing \([^ ]*\) (\([^)]*\))$/\1 \2/p' "$log" | tr -d '\r' | sort -u > "$out/build-packages.txt"
[ -s "$out/build-packages.txt" ] || { echo "no installed packages found in $log" >&2; exit 1; }
echo "$(wc -l < "$out/build-packages.txt") build packages"

while read -r name ver; do
    curl -fsSL --retry 4 -o "$out/apks/$name-$ver.apk" "https://packages.wolfi.dev/os/$arch/$name-$ver.apk"
done < "$out/build-packages.txt"

# Bazel's repository cache holds every external dependency, keyed by its sha256.
[ -d "$cache/bazel-repo" ] || { echo "no Bazel repository cache in $cache" >&2; exit 1; }
tar -C "$cache" --sort=name --owner=0 --group=0 --numeric-owner -cf - bazel-repo | zstd -q -19 -T0 -o "$out/bazel-repo.tar.zst"

# The source tarball and Bazel binary, checked against the recipe's hashes.
recipe="${RECIPE:-mongod-8.0.yaml}"
field() { sed -n "s/^  $1: //p" "$recipe" | head -1 | tr -d '"'; }
case "$arch" in x86_64) barch=x86_64 ;; aarch64) barch=arm64 ;; *) echo "bad arch: $arch" >&2; exit 2 ;; esac
bver="$(field bazel-version)"
get() { # url sha256 name
    curl -fsSL --retry 4 -o "$out/sources/$3" "$1"
    echo "$2  $out/sources/$3" | sha256sum -c --quiet -
}
get "https://github.com/mongodb/mongo/archive/$(field commit).tar.gz" \
    "$(grep -A2 'mongo/archive/' "$recipe" | sed -n 's/.*expected-sha256: //p' | head -1)" \
    "mongo-$(field commit).tar.gz"
get "$(field bazel-base)/$bver/bazel-$bver-linux-$barch" \
    "$(grep -A1 "linux-$barch\$" "$recipe" | sed -n 's/.*expected-sha256: //p' | head -1)" \
    "bazel-$bver-linux-$barch"

# Bazel fetches git_override modules with git, outside its repository cache. Each is kept as a
# bare repository, checked to hold the pinned commit.
src="$out/sources/mongo-$(field commit).tar.gz"
mkdir -p "$out/git"
tar -xzOf "$src" --wildcards '*/MODULE.bazel' | awk '
    /^git_override\(/ {o=1; c=""; r=""} o && /commit =/ {c=$3} o && /remote =/ {r=$3}
    o && /^\)/ {o=0; gsub(/[",]/, "", c); gsub(/[",]/, "", r); print r, c}' |
while read -r remote commit; do
    dir="$out/git/${remote#https://}.git"
    git clone -q --bare "$remote" "$dir"
    git -C "$dir" cat-file -e "$commit^{commit}"
    echo "git: $remote at $commit"
done
tar -C "$out" --sort=name --owner=0 --group=0 --numeric-owner -cf - git | zstd -q -19 -T0 -o "$out/git-repos.tar.zst"
rm -rf "$out/git"

(cd "$out" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS)
du -sh "$out"
