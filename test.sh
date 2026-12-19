#!/usr/bin/env bash
# Runs MongoDB's own tests against a build, in a Wolfi container set up like the recipe.
# Usage: ./test.sh <package> unit "<bazel test tags>" <arch>
#        ./test.sh <package> resmoke <suite[,suite...]> <arch>   (needs packages/<arch>/<package>-*.apk)
#        ./test.sh <package> install - <arch>   (only checks that the recipe's packages install)
#        ./test.sh <package> repeat "<target> <suite> <test> <runs>" <arch>   (one unit test, many runs)
# <package> is a mongod package such as mongod-9.0. RECIPE_DIR (default .) holds the recipe and
# patches of the build under test. tests/<package>/ holds known exceptions and test patches.
set -euo pipefail

WOLFI=cgr.dev/chainguard/wolfi-base@sha256:08fde33c72c0d405d41a7176291e445d12572ce9adc8fe494aa0be6e92f826a5

[ $# -eq 4 ] || { echo "usage: $0 <package> unit|resmoke|repeat|install <what> <arch>" >&2; exit 2; }
pkg="$1" kind="$2" what="$3" arch="$4"
case "$kind" in unit|resmoke|repeat|install) ;; *) echo "unknown kind: $kind" >&2; exit 2 ;; esac
case "$arch" in x86_64) barch=x86_64 darch=amd64 ;; aarch64) barch=arm64 darch=arm64 ;; *) echo "bad arch: $arch" >&2; exit 2 ;; esac

cd "$(dirname "$0")"
recipe_dir="$(realpath "${RECIPE_DIR:-.}")"
recipe="$recipe_dir/$pkg.yaml"
tests="$PWD/tests/$pkg"
[ -f "$recipe" ] && [ -f "$tests/known-exceptions.yml" ] || { echo "no recipe or tests/ for $pkg" >&2; exit 2; }
mkdir -p .cache/melange packages test-results "$tests/patches"

# Everything below is read from the recipe, so the tests use the build's exact inputs.
field() { sed -n "s/^  $1: //p" "$recipe" | head -1 | tr -d '"'; }
version="$(sed -n 's/^  version: "\(.*\)"/\1/p' "$recipe" | head -1)"
commit="$(field commit)"
bazel_version="$(field bazel-version)"
bazel_base="$(field bazel-base)"
src_sha="$(grep -A2 'mongo/archive/' "$recipe" | sed -n 's/.*expected-sha256: //p' | head -1)"
bazel_sha="$(grep -A1 "linux-$barch\$" "$recipe" | sed -n 's/.*expected-sha256: //p' | head -1)"
packages="$(awk '/^    packages:/{p=1; next} p && /^      - /{print $2; next} p && !/^ *#/{exit}' "$recipe" | tr '\n' ' ')"
patches="$(sed -n 's/^ *patches: //p' "$recipe")"
epoch="$(sed -n 's/^ *SOURCE_DATE_EPOCH: "\(.*\)"/\1/p' "$recipe")"
# The recipe's own Bazel settings, as the lines of its .bazelrc.wolfi heredoc.
awk '/cat > .bazelrc.wolfi <<EOF/{p=1; next} p && /^ *EOF$/{exit} p {sub(/^ +/, ""); print}' "$recipe" \
    | sed "s/\${{package.version}}/$version/" > .cache/test.bazelrc
# The recipe's step that writes the files MongoDB's Bazel wrapper would generate, if it has one.
awk '/^  - name: Generate Bazel files$/{g=1; next} g && /^    runs: \|$/{r=1; next}
    r && (/^      / || /^$/) {sub(/^      /, ""); print; next} r {exit}' "$recipe" > .cache/test-generate.sh
for v in version commit bazel_version bazel_base src_sha bazel_sha packages patches epoch; do
    [ -n "${!v}" ] || { echo "could not read $v from $recipe" >&2; exit 1; }
done

# Host memory every 10 s with the largest processes, to explain a runner OOM kill.
[ "$kind" = install ] || (while :; do
    echo "$(date -u +%T) used/avail MB $(free -m | awk 'NR==2{print $3"/"$7}') top: $(ps -eo rss=,comm= --sort=-rss | head -3 | awk '{printf "%s %dMB ", $2, $1/1024}')"
    sleep 10
# Low memory also goes to the job log, which outlasts a runner that dies.
done | tee test-results/memory.log | awk '{split($4, m, "/")} m[2] < 1500 {print; fflush()}') 2>&1 &
trap 'kill $! 2>/dev/null || true' EXIT

# mongod's pin_code_segments test locks its code in memory.
docker run --rm -i --ulimit memlock=-1 \
    -v "$recipe_dir/$pkg":/patches:ro \
    -v "$PWD/.cache/melange":/var/cache/melange \
    -v "$PWD/.cache/test.bazelrc":/tmp/wolfi.bazelrc.in:ro \
    -v "$PWD/packages":/packages:ro \
    -v "$PWD/test-results":/results \
    -v "$tests/known-exceptions.yml":/known-exceptions.yml:ro \
    -v "$tests/python-packages.txt":/python-packages.txt:ro \
    -v "$tests/resmoke-tools.txt":/resmoke-tools.txt:ro \
    -v "$tests/patches":/test-patches:ro \
    -v "$PWD/.cache/test-generate.sh":/tmp/generate.sh:ro \
    -e PKG="$pkg" -e KIND="$kind" -e WHAT="$what" -e ARCH="$arch" -e PACKAGES="$packages" -e PATCHES="$patches" \
    -e SRC_URL="https://github.com/mongodb/mongo/archive/$commit.tar.gz" -e SRC_SHA="$src_sha" \
    -e BAZEL_URL="$bazel_base/$bazel_version/bazel-$bazel_version-linux-$barch" -e BAZEL_SHA="$bazel_sha" \
    -e SOURCE_DATE_EPOCH="$epoch" -e JOBS="${MONGO_JOBS:-12}" \
    --platform "linux/$darch" "$WOLFI" sh -c 'for t in 1 2 3 4; do apk add -q --no-cache bash tzdata wget iproute2 openssl && exec bash -s; sleep $((t * 20)); done; exit 1' <<'INNER'
set -euo pipefail
step() { echo "== test.sh: $*"; }
# Says in plain words why apk cannot install the packages, after its own output.
explain() {
    apk info -v 2>/dev/null > /tmp/installed
    awk '# "name-1.2-r3" as "name 1.2-r3", and "name>=1.2-r3" as "name 1.2-r3 or newer".
        function ver(p) {return match(p, /-[^-]+-r[0-9]+$/) ? substr(p, RSTART + 1) : p}
        function spaced(p) {return match(p, /-[^-]+-r[0-9]+$/) ? substr(p, 1, RSTART - 1) " " substr(p, RSTART + 1) : p}
        function need(d) {if (sub(/>=/, " ", d)) return d " or newer"; sub(/=/, " ", d); return d}
        NR == FNR {installed[$1]; next}
        /^  [^ ].*:$/ {pkg=$0; gsub(/^  |:$/, "", pkg); next}
        /^    [a-z]/ {label=$0; sub(/:.*/, "", label); sub(/^    [a-z ]*: /, "")}
        {gsub(/^ +|\]$/, ""); split($0, by, "[")}
        label ~ /breaks/ {print (by[1] == "world" ? "The recipe" : spaced(by[1])) " needs " need(by[2]) \
            ", but " (pkg in installed ? "wolfi-base" : "Wolfi") " has " ver(pkg) "."}
        label ~ /required by/ && pkg ~ /no such package/ {print "Wolfi has no package " need(by[2]) "."}' \
        /tmp/installed "$1" | sort -u | sed 's/^/== test.sh: reason: /'
}
# A package server error is retried, a version conflict is not.
for t in 1 2 3 4; do
    # shellcheck disable=SC2086
    apk add -q --no-cache $PACKAGES > /tmp/apk.log 2>&1 && break
    rc=$?
    if [ "$t" = 4 ] || ! grep -q 'remote server returned error\|network error\|temporary error' /tmp/apk.log; then
        cat /tmp/apk.log; explain /tmp/apk.log; exit "$rc"
    fi
    step "package server error, retrying in $((t * 20)) seconds"; sleep $((t * 20))
done
if [ "$KIND" = install ]; then
    step "the recipe's packages install"
    exit 0
fi
# Some auth tests find the host's own address with /usr/sbin/ip, its path on MongoDB's CI hosts.
[ -e /usr/sbin/ip ] || ln -s "$(command -v ip)" /usr/sbin/ip
# MongoDB's tests expect an ordinary user. As root, permission checks always pass.
adduser -D -h /home/build -u 1000 build
export HOME=/home/build
mkdir -p "$HOME/.wolfi" && cd "$HOME"
step "source and Bazel"
wget -q -O /tmp/src.tar.gz "$SRC_URL"
echo "$SRC_SHA  /tmp/src.tar.gz" | sha256sum -c -
tar -xzf /tmp/src.tar.gz --strip-components=1 && rm /tmp/src.tar.gz
wget -q -O "$HOME/.wolfi/bazel" "$BAZEL_URL"
echo "$BAZEL_SHA  $HOME/.wolfi/bazel" | sha256sum -c -
chmod 755 "$HOME/.wolfi/bazel"
for p in $PATCHES; do patch -p1 -s < "/patches/$p"; done
# Fixes to upstream tests only. mongod's own sources stay as the recipe builds them.
for p in /test-patches/*.patch; do
    [ -e "$p" ] || continue
    step "test patch $(basename "$p")"
    patch -p1 -s < "$p"
done
eval "cat <<EOF
$(cat /tmp/wolfi.bazelrc.in)
EOF" > .bazelrc.wolfi
if [ "$KIND" = resmoke ]; then
    step "installing the packaged mongod"
    apk add -q --no-cache --allow-untrusted /packages/"$ARCH"/"$PKG"-*.apk
fi
# Some unit tests and resmoke's fixtures put their data under /data, as on MongoDB's CI hosts.
mkdir -p /data/db
# Bazel updates the timestamps of cache entries it reads, which only their owner may do.
chown -R build:build "$HOME" /results /var/cache/melange /data

cat > /tmp/as-build.sh <<'USER'
set -euo pipefail
step() { echo "== test.sh: $*"; }
cd "$HOME"
bazel() { "$HOME/.wolfi/bazel" --output_user_root="$HOME/bazel-root" --bazelrc=.bazelrc.wolfi "$@"; }
if [ -s /tmp/generate.sh ]; then
    step "generating Bazel files as the recipe does"
    bash -euo pipefail /tmp/generate.sh
fi
build_flags=(--jobs="$JOBS" --local_resources=cpu="$JOBS")
case "$KIND" in
unit)
    step "unit tests: $WHAT"
    # Test case names from known-exceptions.yml, skipped through a negative lookahead filter.
    skip="$(awk '/^unit:/{u=1; next} /^[a-z]/{u=0} u && /- test:/{print $3}' /known-exceptions.yml | paste -sd'|')"
    filter=()
    if [ -n "$skip" ]; then
        echo "known exceptions, not run: $skip"
        filter=(--test_arg="--filter=^(?!(?:$skip)\$)")
    fi
    rc=0
    # A test that fails and then passes on its retry shows as FLAKY in the summary.
    bazel test "${build_flags[@]}" "${filter[@]}" --keep_going --test_output=errors --cache_test_results=no \
        --flaky_test_attempts=2 \
        --local_test_jobs="$JOBS" --test_tag_filters="$WHAT" --build_tag_filters="$WHAT" \
        //src/mongo/... 2>&1 | tee /tmp/unit.log || rc=$?
    cp -rL bazel-testlogs /results/testlogs 2>/dev/null || true
    # One line for the release's test report: targets passed, flaky and failed.
    passed="$(grep -cE '^//.* PASSED in' /tmp/unit.log || true)"
    flaky="$(grep -cE '^//.* FLAKY,' /tmp/unit.log || true)"
    failed="$(grep -cE '^//.* (FAILED|TIMEOUT|NO STATUS)' /tmp/unit.log || true)"
    printf 'unit\t%s\t%s\t%s targets passed, %s flaky, %s failed\n' "$WHAT" "$ARCH" \
        "$passed" "$flaky" "$failed" > /results/summary.tsv
    exit "$rc"
    ;;
repeat)
    # One unit test, run alone and then with other runs in parallel, to tell timing from bugs.
    read -r target suite name runs <<< "$WHAT"
    rc=0
    for parallel in 1 "$JOBS"; do
        step "repeat: $suite/$name, $runs runs, $parallel at a time"
        bazel test "${build_flags[@]}" --keep_going --test_output=summary --cache_test_results=no \
            --runs_per_test="$runs" --local_test_jobs="$parallel" \
            --test_arg=--suite="$suite" --test_arg=--filter="^$name\$" "$target" || rc=$?
        mkdir -p "/results/parallel-$parallel"
        cp -rL bazel-testlogs/. "/results/parallel-$parallel/" 2>/dev/null || true
    done
    exit "$rc"
    ;;
resmoke)
    # WHAT is one suite or a comma separated list, run one after another.
    suites="${WHAT//,/ }"
    # The programs and libraries the tests start, listed per line in resmoke-tools.txt.
    step "building the tools the tests start"
    grep -v '^#' /resmoke-tools.txt | awk 'NF' > /tmp/tools.txt
    bazel build "${build_flags[@]}" $(awk '{print $1}' /tmp/tools.txt)
    mkdir -p /tmp/install/bin
    ln -s /usr/bin/mongod /tmp/install/bin/mongod
    while read -r label dir; do
        mkdir -p "/tmp/install/$dir"
        files="$(bazel cquery --output=files "$label" 2>/dev/null)"
        [ -n "$files" ] || { echo "no output files for $label" >&2; exit 1; }
        echo "$files" | xargs cp -L -t "/tmp/install/$dir/"
    done < /tmp/tools.txt
    # 9.0 generates the test certificates at build time, where 8.0 keeps them in the tree.
    if [ -f x509/BUILD.bazel ]; then
        step "generating the test certificates"
        bazel build "${build_flags[@]}" //x509:generate_main_certificates
        mkdir -p /tmp/install/bin/x509 && cp -rL bazel-bin/x509/. /tmp/install/bin/x509/
    fi
    export PATH="/tmp/install/bin:$PATH"
    extra_args=()
    case " $suites " in *" dbtest "*)
        step "building dbtest"
        bazel build "${build_flags[@]}" //src/mongo/dbtests:dbtest
        cp -L bazel-bin/src/mongo/dbtests/dbtest /tmp/install/bin/
        extra_args+=(--dbtest=/tmp/install/bin/dbtest)
        ;;
    esac
    case " $suites " in *" integration_tests_"*)
        # Found the way MongoDB's Bazel wrapper finds them, keeping those this build supports.
        step "building the C++ integration tests"
        # Some 9.0 targets reference enterprise packages, so the query goes on past them.
        { bazel cquery "kind(extract_debuginfo_test, attr(tags, '\\bmongo_integration_test\\b', //src/...))" \
            --output=starlark --starlark:file=bazel/wrapper_hook/target_compatable.cquery --keep_going || true; } \
            | awk '$2 == "True" {sub(/^@+/, "", $1); print $1}' > /tmp/integration_labels.txt
        mapfile -t labels < /tmp/integration_labels.txt
        [ "${#labels[@]}" -gt 0 ] || { echo "no integration tests found" >&2; exit 1; }
        bazel build "${build_flags[@]}" "${labels[@]}"
        sed 's#^//#bazel-bin/#; s#:#/#' /tmp/integration_labels.txt > /tmp/integration_tests.txt
        while read -r t; do [ -x "$t" ] || { echo "missing $t" >&2; exit 1; }; done < /tmp/integration_tests.txt
        # A background check skips a few tests that upset it, named by MongoDB's install path.
        hook=buildscripts/resmokelib/testing/hooks/metadata_consistency.py
        while read -r t; do
            sed -i "s#\"bazel-bin/install/bin/${t##*/}\"#\"$t\"#" "$hook"
        done < /tmp/integration_tests.txt
        if grep -n '"bazel-bin/install/bin/' "$hook"; then echo "skipped tests not found" >&2; exit 1; fi
        ;;
    esac
    # MongoDB's own Python, which Bazel already fetched. Poetry fails to build some of the
    # lock's old source-only packages, so pip installs resmoke's needs at the lock's versions.
    step "resmoke's Python environment"
    "$(bazel info output_base)/external/_main~setup_mongo_python_toolchains~py_host/dist/bin/python3" \
        -m venv /tmp/venv
    set +u && . /tmp/venv/bin/activate && set -u
    python - > /tmp/constraints.txt <<'PY'
import tomllib
from pip._vendor.packaging.markers import Marker
from pip._vendor.packaging.version import Version
# Markers limit an entry to some platforms, either in all its groups or in each group named.
def applies(p):
    m = p.get("markers", {})
    if isinstance(m, str):
        return Marker(m).evaluate({"extra": ""})
    return any(g not in m or Marker(m[g]).evaluate({"extra": ""}) for g in p["groups"])
best = {}
# The newest version of each package from PyPI that this platform uses. Entries from a URL are
# other platforms' builds.
for p in tomllib.load(open("poetry.lock", "rb"))["package"]:
    if p.get("source", {}).get("type") == "url" or not applies(p):
        continue
    v = Version(p["version"])
    if p["name"] not in best or v > best[p["name"]]:
        best[p["name"]] = v
for name, v in sorted(best.items()):
    print(f"{name}=={v}")
PY
    pip install --disable-pip-version-check -c /tmp/constraints.txt -r /python-packages.txt
    # resmoke normally writes this from git, which a source tarball does not have.
    mongod --version | sed -n 's/^db version v/mongo_version: /p' > .resmoke_mongo_version.yml
    rc=0
    : > /results/summary.tsv
    for suite in $suites; do
        # The OCSP tests share fixed ports, such as 8100 for the mock responder, and each
        # concurrency test runs many client threads against its own cluster, more than a 16 GB
        # runner holds three at a time. Those run one test at a time.
        resmoke_jobs="$JOBS"
        suite_args=()
        case "$suite" in ocsp|concurrency*) resmoke_jobs=1 ;; esac
        # Each node of a replica set would size its WiredTiger cache to half the runner's memory.
        case "$suite" in concurrency*) suite_args=(--storageEngineCacheSizeGB=1) ;; esac
        # A copy of the suite without the tests listed in known-exceptions.yml.
        SUITE="$suite" python - <<'PY'
import glob, os, yaml
suite = os.environ["SUITE"]
# 9.0 moved some suites to generated matrix suites.
path = next(p for p in (f"buildscripts/resmokeconfig/suites/{suite}.yml",
                        f"buildscripts/resmokeconfig/matrix_suites/generated_suites/{suite}.yml")
            if os.path.exists(p))
cfg = yaml.safe_load(open(path))
known = yaml.safe_load(open("/known-exceptions.yml"))["resmoke"]
skip = [e["test"] for e in (known.get(suite) or [])]
selector = cfg.setdefault("selector", {}) or {}
cfg["selector"] = selector
# resmoke refuses to exclude a file the suite would not run, so any_suite entries are
# added only where the suite's roots include them and nothing excludes them already.
roots = {f for r in selector.get("roots") or [] for f in glob.glob(r, recursive=True)}
already = {f for r in selector.get("exclude_files") or [] for f in glob.glob(r, recursive=True)}
skip += [e["test"] for e in (known.get("any_suite") or []) if e["test"] in roots - already]
if skip:
    selector["exclude_files"] = (selector.get("exclude_files") or []) + skip
# The upstream list comes from install rules this build does not use, see test.sh.
if suite.startswith("integration_tests_"):
    selector["root"] = "/tmp/integration_tests.txt"
for t in skip:
    print(f"known exception, not run: {t}")
os.makedirs("/tmp/suites", exist_ok=True)
yaml.safe_dump(cfg, open(f"/tmp/suites/{suite}.yml", "w"), sort_keys=False)
PY
        step "resmoke suite: $suite"
        # The full output, every server log line, goes to a file kept with the results. The
        # console shows resmoke's own progress lines. Some suites log gigabytes.
        python buildscripts/resmoke.py run --suites="/tmp/suites/$suite.yml" --installDir=/tmp/install/bin \
            "${extra_args[@]}" "${suite_args[@]}" --jobs="$resmoke_jobs" --continueOnFailure \
            --reportFile="/results/$suite.json" 2>&1 | tee "/tmp/resmoke-$suite.log" \
            | grep --line-buffered -E '^\[(resmoke|executor)[]:]' || rc=1
        gzip -c "/tmp/resmoke-$suite.log" > "/results/$suite.log.gz"
        # resmoke's own summary line, for the release's test report.
        line="$(grep -m1 -oE "Summary of [^ ]*$suite(\.yml)? suite: .*" "/tmp/resmoke-$suite.log" \
            | sed 's/^Summary of [^:]*: //' || true)"
        printf 'resmoke\t%s\t%s\t%s\n' "$suite" "$ARCH" "${line:-no summary, the suite did not finish}" \
            >> /results/summary.tsv
        # The summary with any failed tests, on the console.
        grep -m1 -A40 -E "\] Summary of [^ ]*$suite(\.yml)? suite:" "/tmp/resmoke-$suite.log" | head -45 || true
        rm -f "/tmp/resmoke-$suite.log"
    done
    exit "$rc"
    ;;
esac
USER
exec su build -s /bin/bash -c "HOME=$HOME KIND='$KIND' WHAT='$WHAT' ARCH='$ARCH' JOBS='$JOBS' bash /tmp/as-build.sh"
INNER
