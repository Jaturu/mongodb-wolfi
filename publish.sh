#!/usr/bin/env bash
# Signs tested packages with the project key and lays out the release and apk repository.
# Usage: SIGNING_KEY_B64=... PACKAGE=mongod-<version>|mongosh|mongod-entrypoint ./publish.sh <packages dir> <results dir>
# In:  <packages>/<arch>/ from the build, <results>/**/summary.tsv from the tests.
# Out: dist/ (release assets, TEST-RESULTS.md) and site/ (the apk repository for Pages).
set -euo pipefail

MELANGE=cgr.dev/chainguard/melange@sha256:5bfe28fbe3770bdf4c9a953f670f6afa08fbb07f1597a70c255b765e97a60299
KEEP=5   # releases of each package kept in the apk repository. All stay on the releases page.
PACKAGE="${PACKAGE:?set PACKAGE to the package to publish}"
# Release tags of each package, as release.yml and package.yml create them: v<version> for
# each mongod recipe here, such as v9.0.8-r0 for mongod-9.0.
TAGS=('^mongosh-v' '^mongod-entrypoint-v')
for r in mongod-[0-9]*.yaml; do
    line="${r#mongod-}"; line="${line%.yaml}"
    TAGS+=("^v${line//./[.]}[.]")
done

[ $# -eq 2 ] || { echo "usage: $0 <packages dir> <results dir>" >&2; exit 2; }
pkgs="$(realpath "$1")" results="$(realpath "$2")"
cd "$(dirname "$0")"
rm -rf dist site work && mkdir -p dist site work

# The key exists only in work/ for the run of this script.
trap 'shred -u work/mongodb-wolfi.rsa 2>/dev/null || true' EXIT
( umask 077 && printf '%s' "$SIGNING_KEY_B64" | base64 -d > work/mongodb-wolfi.rsa )
cp mongodb-wolfi.rsa.pub work/
melange() { docker run --rm --user "$(id -u):$(id -g)" -v "$PWD/work":/work -w /work "$MELANGE" "$@"; }

: > dist/SHA256SUMS
version=""
for arch in x86_64 aarch64; do
    apk="$(ls "$pkgs/$arch/$PACKAGE"-[0-9]*.apk)"
    name="$(basename "$apk")"
    v="${name#"$PACKAGE"-}"; v="${v%.apk}"
    [ -z "$version" ] || [ "$version" = "$v" ] || { echo "version mismatch: $version and $v" >&2; exit 1; }
    version="$v"
    mkdir -p "work/$arch"
    cp "$apk" "work/$arch/"
    melange sign --signing-key mongodb-wolfi.rsa "$arch/$name"
    # Signing replaces only the signature. The data section must be the one the build recorded.
    # Builds before entries carried the architecture list the bare file name.
    sed -E "s#  ($name:)#  $arch/\1#" "$pkgs/$arch/SHA256SUMS" > "work/$arch.sums"
    want="$(awk -v e="$arch/$name:data" '$2 == e {print $1}' "work/$arch.sums")"
    got="$(tar -xzOf "work/$arch/$name" .PKGINFO 2>/dev/null | sed -n 's/^datahash = //p')"
    [ -n "$want" ] && [ "$want" = "$got" ] || { echo "$arch: data hash changed when signing" >&2; exit 1; }
    grep -F "  $arch/$name:" "work/$arch.sums" >> dist/SHA256SUMS
    echo "$(sha256sum "work/$arch/$name" | cut -d' ' -f1)  $arch/$name" >> dist/SHA256SUMS
    cp "work/$arch/$name" "dist/${name%.apk}.$arch.apk"
    tar -xzOf "work/$arch/$name" --wildcards 'var/lib/db/sbom/*.spdx.json' 2>/dev/null \
        > "dist/${name%.apk}.$arch.spdx.json"
done
cp mongodb-wolfi.rsa.pub dist/

# The test report, from one summary line per test job.
{
    echo "## Test results for $PACKAGE $version"
    echo
    echo "| Tier | Test | Suites or groups | Architecture | Result |"
    echo "| --- | --- | --- | --- | --- |"
    find "$results" -name summary.tsv | sort | while read -r f; do
        tier="$(basename "$(dirname "$f")" | cut -d- -f2)"
        awk -F'\t' -v t="$tier" '{printf "| %s | %s | %s | %s | %s |\n", t, $1, $2, $3, $4}' "$f"
    done
    echo
    echo "Tests listed in known-exceptions.yml were left out, each with its reason there."
} > dist/TEST-RESULTS.md

# The apk repository: the newest releases of every package, this one included, one index per
# architecture. Nothing in it is rebuilt, the apks come from the releases page as published.
for arch in x86_64 aarch64; do mkdir -p "site/$arch"; done
tags="$(gh release list --limit 200 --json tagName --jq '.[].tagName')"
for pattern in "${TAGS[@]}"; do
    echo "$tags" | { grep -E "$pattern" || true; } | head -n "$KEEP" | while read -r tag; do
        gh release download "$tag" --dir work/old --pattern '*.apk' --clobber
    done
done
for arch in x86_64 aarch64; do
    # This release's own packages win over a copy of the same release already published.
    for f in work/old/*."$arch".apk dist/*."$arch".apk; do
        [ -e "$f" ] || continue
        b="$(basename "$f")"
        cp "$f" "work/$arch/${b%.$arch.apk}.apk"
    done
    mapfile -t apks < <(cd work && ls "$arch"/*.apk)
    melange index -a "$arch" -o "$arch/APKINDEX.tar.gz" --signing-key mongodb-wolfi.rsa "${apks[@]}"
    cp work/"$arch"/*.apk work/"$arch"/APKINDEX.tar.gz "site/$arch/"
done
cp mongodb-wolfi.rsa.pub site/
listed="$(printf '%s\n' mongod-[0-9]*.yaml | sed 's/\.yaml$//' | sort -V | paste -sd, - | sed 's/,/, /g')"
cat > site/index.html <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>mongodb-wolfi apk repository | Jaturu</title>
<meta name="description" content="Signed Wolfi apk repository with $listed and mongosh, built from source and tested with MongoDB's own tests.">
<link rel="canonical" href="https://jaturu.github.io/mongodb-wolfi/">
<meta name="color-scheme" content="dark">
<style>
body {
  margin: 0; min-height: 100vh; color: #e4e5ee; background-color: #05060f;
  background-image: radial-gradient(ellipse 70% 55% at 0% 100%, rgba(52, 44, 140, .45), transparent 70%),
    radial-gradient(ellipse 55% 45% at 100% 0%, rgba(92, 50, 150, .22), transparent 70%);
  background-attachment: fixed;
  font: 16px/1.55 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
}
main { max-width: 46rem; margin: 0 auto; padding: 3.5rem 1.25rem; }
h1 { font-size: 1.8rem; margin: 0 0 .5rem; }
h2 { font-size: 1rem; margin: 2rem 0 .5rem; }
p { color: #9a9db3; }
a { color: #9aa8ff; text-decoration: none; }
a:hover { text-decoration: underline; }
pre {
  background: rgba(22, 23, 42, .7); border: 1px solid rgba(140, 140, 220, .16);
  border-radius: 8px; padding: .9rem 1rem; overflow-x: auto; font-size: .9rem;
}
</style>
</head>
<body>
<main>
<h1>mongodb-wolfi apk repository</h1>
<p>A signed apk repository for Wolfi with $listed, mongosh and mongod-entrypoint. The packages are
built from source and tested with MongoDB's own tests. Source, build notes and every release are in
<a href="https://github.com/$GITHUB_REPOSITORY">$GITHUB_REPOSITORY</a>.</p>
<h2>Install on a Wolfi based image</h2>
<pre>FROM cgr.dev/chainguard/wolfi-base
ADD https://jaturu.github.io/mongodb-wolfi/mongodb-wolfi.rsa.pub /etc/apk/keys/
RUN echo https://jaturu.github.io/mongodb-wolfi &gt;&gt; /etc/apk/repositories &amp;&amp; apk add --no-cache mongod-8.0</pre>
<p><a href="mongodb-wolfi.rsa.pub">Public key</a> · <a href="https://github.com/Jaturu/wolfi-images">Container images</a> · <a href="https://jaturu.github.io/">All Jaturu projects</a></p>
</main>
</body>
</html>
EOF
echo "version=$version"
