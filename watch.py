#!/usr/bin/env python3
"""Moves a recipe to its newest upstream release, or the pinned build packages to Wolfi's newest.

Usage: ./watch.py mongod-<version>|mongosh|packages
Newer packages also move the wolfi-base image of the test scripts, if they install in it.
Edits the recipes in place and writes the pull request text to $SUMMARY (watch-summary.md).
Nothing is built here. The pull request shows the change, the release workflow builds it.
"""
import glob
import hashlib
import json
import os
import re
import subprocess
import sys
import tarfile
import tempfile
import urllib.request

os.chdir(os.path.dirname(os.path.abspath(__file__)))
MONGOD = sorted(r.removesuffix(".yaml") for r in glob.glob("mongod-[0-9]*.yaml"))
RECIPES = [f"{m}.yaml" for m in MONGOD] + ["mongosh.yaml", "mongod-entrypoint.yaml"]
# The scripts that pin the wolfi-base image tests run in, always to the same digest.
WOLFI_SCRIPTS = ["test.sh", "test-mongosh.sh"]
WOLFI_PIN = re.compile(r"^WOLFI=(cgr\.dev/chainguard/wolfi-base)@(sha256:[0-9a-f]{64})$", re.M)
SUMMARY = os.environ.get("SUMMARY", "watch-summary.md")


def fetch(url, dest=None):
    req = urllib.request.Request(url)
    token = os.environ.get("GH_TOKEN")
    if token and url.startswith("https://api.github.com/"):
        req.add_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(req, timeout=600) as r:
        if dest is None:
            return r.read()
        h = hashlib.sha256()
        with open(dest, "wb") as f:
            while chunk := r.read(1 << 20):
                h.update(chunk)
                f.write(chunk)
        return h.hexdigest()


def latest_tag(repo, pattern):
    """Newest tag fully matching pattern (numeric groups), and the commit it points to."""
    out = subprocess.run(["git", "ls-remote", "--tags", f"https://github.com/{repo}"],
                         check=True, capture_output=True, text=True).stdout
    tags = {}
    for line in out.splitlines():
        sha, ref = line.split("\t")
        name = ref.removeprefix("refs/tags/")
        peeled = name.endswith("^{}")
        name = name.removesuffix("^{}")
        m = re.fullmatch(pattern, name)
        if m and (peeled or name not in tags):
            tags[name] = (tuple(int(g) for g in m.groups()), sha)
    name = max(tags, key=lambda t: tags[t][0])
    return name, tags[name][1]


def commit_epoch(repo, sha):
    from datetime import datetime
    c = json.loads(fetch(f"https://api.github.com/repos/{repo}/commits/{sha}"))
    return int(datetime.fromisoformat(c["commit"]["committer"]["date"].replace("Z", "+00:00")).timestamp())


def sub1(pattern, repl, text):
    """re.sub that must change exactly one place."""
    new, n = re.subn(pattern, repl, text, flags=re.M)
    if n != 1:
        sys.exit(f"expected one match for {pattern!r}, found {n}")
    return new


def vkey(v):
    return tuple(int(x) for x in v.split("."))


def source_bump(recipe, repo, pattern, tag_prefix, archive_marker):
    """Common part of a release bump. Returns (text, old, new, tag, commit, tarball) or None."""
    text = open(recipe).read()
    old = re.search(r'^  version: "([^"]+)"', text, re.M).group(1)
    tag, commit = latest_tag(repo, pattern)
    new = tag.removeprefix(tag_prefix)
    if vkey(new) <= vkey(old):
        print(f"{recipe}: {old} is current (newest tag {tag})")
        return None
    tarball = os.path.join(tempfile.mkdtemp(), "src.tar.gz")
    sha = fetch(f"https://github.com/{repo}/archive/{commit}.tar.gz", tarball)
    text = sub1(r'^  version: "[^"]+"', f'  version: "{new}"', text)
    text = sub1(r"^  epoch: \d+$", "  epoch: 0", text)
    text = sub1(r"^  # Tag \S+\.$", f"  # Tag {tag}.", text)
    text = sub1(r"^  commit: [0-9a-f]{40}$", f"  commit: {commit}", text)
    text = sub1(rf"({re.escape(archive_marker)}.*\n\s+expected-sha256: )[0-9a-f]{{64}}", rf"\g<1>{sha}", text)
    text = sub1(r'^    SOURCE_DATE_EPOCH: "\d+"', f'    SOURCE_DATE_EPOCH: "{commit_epoch(repo, commit)}"', text)
    return text, old, new, tag, commit, tarball


def apply_patches(tarball, patches):
    """Applies the patches in order to a fresh source tree. Returns lines for the summary."""
    lines = []
    with tempfile.TemporaryDirectory() as src:
        subprocess.run(["tar", "-xzf", tarball, "-C", src, "--strip-components=1"], check=True)
        for p in patches:
            r = subprocess.run(["patch", "-p1", "--batch", "--forward", "-d", src, "-i", os.path.abspath(p)],
                               capture_output=True, text=True)
            if r.returncode == 0:
                lines.append(f"- `{p}` applies")
            else:
                tail = "\n".join((r.stdout + r.stderr).strip().splitlines()[-8:])
                lines.append(f"- `{p}` **does not apply**\n\n```\n{tail}\n```")
        bazel = {}
        for f in (".bazelversion", ".bazeliskrc"):
            path = os.path.join(src, f)
            bazel[f] = open(path).read().strip() if os.path.exists(path) else ""
    return lines, bazel


def mongod(pkg):
    recipe = f"{pkg}.yaml"
    major, minor = pkg.removeprefix("mongod-").split(".")
    r = source_bump(recipe, "mongodb/mongo", rf"r({major})\.({minor})\.(\d+)", "r", "mongo/archive/")
    if not r:
        return
    text, old, new, tag, commit, tarball = r
    patches = [f"{pkg}/{p}" for p in re.search(r"^ *patches: (.*)$", text, re.M).group(1).split()]
    patches += sorted(glob.glob(f"tests/{pkg}/patches/*.patch"))
    lines, bazel = apply_patches(tarball, patches)
    os.remove(tarball)

    notes = []
    cur = re.search(r"^  bazel-version: (\S+)$", text, re.M).group(1)
    want = bazel[".bazelversion"]
    base = re.search(r"^BAZELISK_BASE_URL=(\S+)$", bazel[".bazeliskrc"], re.M)
    if want and want != cur:
        if not base:
            sys.exit("the new source changes Bazel but has no BAZELISK_BASE_URL")
        text = sub1(r"^  bazel-version: \S+$", f"  bazel-version: {want}", text)
        text = sub1(r"^  bazel-base: \S+$", f"  bazel-base: {base.group(1)}", text)
        for arch in ("x86_64", "arm64"):
            with tempfile.TemporaryDirectory() as d:
                sha = fetch(f"{base.group(1)}/{want}/bazel-{want}-linux-{arch}", os.path.join(d, "bazel"))
            text = sub1(rf"(linux-{arch}\n\s+expected-sha256: )[0-9a-f]{{64}}", rf"\g<1>{sha}", text)
        notes.append(f"MongoDB's Bazel changes from `{cur}` to `{want}`.")
    open(recipe, "w").write(text)

    with open(SUMMARY, "w") as s:
        s.write(f"# {pkg} {new}\n\n")
        s.write(f"MongoDB tagged [{tag}](https://github.com/mongodb/mongo/releases/tag/{tag}) at "
                f"`{commit}`. The recipe moves from {old} to {new}, with the new source hash and "
                f"commit date.\n\n")
        for n in notes:
            s.write(n + "\n\n")
        s.write("Patches, applied in order to the new source:\n\n" + "\n".join(lines) + "\n\n")
        s.write("Nothing is built for this pull request. After merging, the release workflow builds, "
                "tests and publishes the new version.\n")
    print(open(SUMMARY).read())


def mongosh():
    recipe = "mongosh.yaml"
    r = source_bump(recipe, "mongodb-js/mongosh", r"v(\d+)\.(\d+)\.(\d+)", "v", "mongosh/archive/")
    if not r:
        return
    text, old, new, tag, commit, tarball = r
    os.remove(tarball)
    open(recipe, "w").write(text)
    with open(SUMMARY, "w") as s:
        s.write(f"# mongosh {new}\n\n")
        s.write(f"mongosh tagged [{tag}](https://github.com/mongodb-js/mongosh/releases/tag/{tag}) at "
                f"`{commit}`. The recipe moves from {old} to {new}, with the new source hash and "
                f"commit date.\n\n")
        s.write("Nothing is built for this pull request. After merging, the mongosh workflow builds, "
                "tests and publishes the new version.\n")
    print(open(SUMMARY).read())


def apkindex(arch):
    """Every version of every package in Wolfi's index for one architecture."""
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "APKINDEX.tar.gz")
        fetch(f"https://packages.wolfi.dev/os/{arch}/APKINDEX.tar.gz", path)
        with tarfile.open(path) as tf:
            data = tf.extractfile("APKINDEX").read().decode()
    versions = {}
    for block in data.split("\n\n"):
        f = dict(line.split(":", 1) for line in block.splitlines() if ":" in line)
        if "P" in f and "V" in f:
            versions.setdefault(f["P"], set()).add(f["V"])
    return versions


def newest_wolfi():
    """The pinned wolfi-base image's newest digest."""
    image = WOLFI_PIN.search(open("test.sh").read()).group(1)
    digest = subprocess.run(["docker", "buildx", "imagetools", "inspect", f"{image}:latest",
                             "--format", "{{.Manifest.Digest}}"],
                            check=True, capture_output=True, text=True).stdout.strip()
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
        sys.exit(f"unexpected digest for {image}:latest: {digest!r}")
    return image, digest


def check_install():
    """Installs each mongod recipe's packages in the test image. Returns the errors."""
    errors = []
    for m in MONGOD:
        r = subprocess.run(["./test.sh", m, "install", "-", os.uname().machine],
                           capture_output=True, text=True)
        if r.returncode:
            # Leave out apk's long list of everything that needs libc.
            out = [line for line in (r.stdout + r.stderr).splitlines() if "[so:" not in line]
            errors.append(f"{m}: the packages do not install in wolfi-base\n" + "\n".join(out[-100:]))
    return errors


def packages():
    pin = re.compile(r"^      - ([A-Za-z0-9._+-]+)=(\S+)$", re.M)
    names = sorted({m.group(1) for r in RECIPES for m in pin.finditer(open(r).read())})
    image, digest = newest_wolfi()
    # apk itself picks the newest version, from the x86_64 index.
    out = subprocess.run(["docker", "run", "--rm", f"{image}@{digest}", "sh", "-c",
                          "apk update -q && apk search -x " + " ".join(names)],
                         check=True, capture_output=True, text=True).stdout
    newest = {}
    for line in out.split():
        name, ver, rel = line.rsplit("-", 2)
        newest[name] = f"{ver}-{rel}"
    arm = apkindex("aarch64")

    before = {f: open(f).read() for f in RECIPES + WOLFI_SCRIPTS}
    changes, held = [], []
    for recipe in RECIPES:
        text = open(recipe).read()

        def bump(m):
            name, cur = m.group(1), m.group(2)
            new = newest.get(name)
            if not new or new == cur:
                return m.group(0)
            if new not in arm.get(name, ()):
                held.append(f"- `{name}` {new} is not in the aarch64 index yet")
                return m.group(0)
            changes.append(f"| `{recipe}` | `{name}` | {cur} | {new} |")
            return f"      - {name}={new}"

        text = pin.sub(bump, text)
        open(recipe, "w").write(text)

    if not changes:
        print("pinned build packages are current")
        for h in held:
            print(h)
        return

    # The test image pins its own glibc and OpenSSL, so it moves together with the packages.
    old_digest = WOLFI_PIN.search(before["test.sh"]).group(2)
    for script in WOLFI_SCRIPTS:
        text = sub1(WOLFI_PIN.pattern, f"WOLFI={image}@{digest}", before[script])
        open(script, "w").write(text)
    errors = check_install()
    if errors:
        for f, text in before.items():
            open(f, "w").write(text)
        print("\n".join(errors))
        # Wolfi can publish a package before the image that has it. Anything else fails.
        if not all("unable to select packages" in e for e in errors):
            sys.exit(1)
        reasons = sorted(set(re.findall(r"^== test\.sh: reason: (.+)$", "\n".join(errors), re.M)))
        why = " ".join(reasons) or "The newest packages do not install in wolfi-base yet."
        print(f"::warning title=Package update held until wolfi-base catches up::{why} "
              "Nothing was changed. The next daily run tries again.")
        return
    with open(SUMMARY, "w") as s:
        s.write("# Newer Wolfi build packages\n\n")
        s.write("Wolfi has newer versions of these pinned build packages.\n\n")
        s.write("| Recipe | Package | Pinned | Newest |\n|---|---|---|---|\n" + "\n".join(changes) + "\n\n")
        if held:
            s.write("Held back until both architectures have them:\n\n" + "\n".join(held) + "\n\n")
        if digest != old_digest:
            s.write(f"The `wolfi-base` image the tests run in moves to `{digest}`.\n\n")
        s.write("The mongod recipes' packages install together in the test image on x86_64.\n\n")
        s.write("Nothing is built for this pull request. The next release builds with these "
                "packages, so merge it before a release, not in the middle of one.\n")
    print(open(SUMMARY).read())


if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in (*MONGOD, "mongosh", "packages"):
        sys.exit(__doc__)
    if sys.argv[1] in MONGOD:
        mongod(sys.argv[1])
    else:
        {"mongosh": mongosh, "packages": packages}[sys.argv[1]]()
