#!/usr/bin/env bash
# Collects everything a mongod build downloaded, so the release can be rebuilt after upstream moves.
# Usage: ./inputs.sh <arch> <build log> <cache dir>
# Writes inputs/<arch>/: build-packages.txt, apks/ (Wolfi signed, exact versions),
# bazel-repo.tar.zst (Bazel repository cache), git-repos.tar.zst (Bazel's git dependencies),
# sources/ (source tarball and Bazel binary) and wheels/ (Python packages pip fetches).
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
recipe="${RECIPE:?set RECIPE to the mongod recipe, such as mongod-9.0.yaml}"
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

# Bazel's Python rules run pip during the build. Keep the files poetry.lock pins for the packages
# the build files name, with their dependencies, plus setuptools and wheel to build sdists.
python3 - "$src" "$arch" "$out/wheels" <<'PY'
import hashlib, json, os, re, sys, tarfile, tomllib, urllib.request
src, arch, out = sys.argv[1:]
os.makedirs(out)
names, lock, minor = set(), None, None
with tarfile.open(src) as t:
    for m in t:
        p = m.name.split("/", 1)[-1]
        if p == "poetry.lock":
            lock = tomllib.load(t.extractfile(m))
        elif p == "bazel/toolchains/python/python_toolchain.bzl":
            # The CPython MongoDB's Bazel setup downloads, 3.11 for 8.0 and 3.13 for 9.0.
            minor = int(re.search(r"cpython-3\.(\d+)\.", t.extractfile(m).read().decode()).group(1))
        elif m.isfile() and (p.startswith("bazel/") or p == "buildscripts/BUILD.bazel"
                             or (p.startswith("src/mongo/") and p.endswith("BUILD.bazel"))):
            names |= {n.lower() for n in re.findall(r'dependency\(\s*"([^"]+)"', t.extractfile(m).read().decode())}
assert lock and minor, "no poetry.lock or Python toolchain in the source"
pk = {p["name"].lower(): p for p in lock["package"]}
need, todo = set(), list(names)
while todo:
    n = todo.pop().replace("_", "-")
    if n not in need and n in pk:
        need.add(n)
        todo += [k.lower() for k in pk[n].get("dependencies", {})]

def fits(fn):  # a wheel pip would take for that CPython on this arch
    if not fn.endswith(".whl"):
        return False
    py, abi, plat = fn[:-4].split("-")[-3:]
    pys = py.split(".")
    return (any(p in ("py3", f"cp3{minor}") for p in pys)
            or (abi == "abi3" and any(p.startswith("cp3") and int(p[3:]) <= minor for p in pys))) and \
        (plat == "any" or any(("manylinux" in p or p.startswith("linux_")) and p.endswith(arch) for p in plat.split(".")))

def get(u, sha):
    data = urllib.request.urlopen(u["url"]).read()
    assert hashlib.sha256(data).hexdigest() == sha, u["filename"]
    open(os.path.join(out, u["filename"]), "wb").write(data)

meta = lambda path: json.load(urllib.request.urlopen(f"https://pypi.org/pypi/{path}/json"))
for n in sorted(need):
    hashes = {f["file"]: f["hash"].split(":", 1)[1] for f in pk[n]["files"]}
    urls = [u for u in meta(f"{n}/{pk[n]['version']}")["urls"] if u["filename"] in hashes]
    sel = [u for u in urls if fits(u["filename"])] or [u for u in urls if u["packagetype"] == "sdist"]
    for u in sel:
        get(u, hashes[u["filename"]])
for n in ("setuptools", "wheel"):
    u = next(u for u in meta(n)["urls"] if u["filename"].endswith("-py3-none-any.whl"))
    get(u, u["digests"]["sha256"])
print(len(os.listdir(out)), "Python files for", len(need), "packages")
PY

(cd "$out" && find . -type f ! -name SHA256SUMS -printf '%P\n' | sort | xargs sha256sum > SHA256SUMS)
du -sh "$out"
