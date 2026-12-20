#!/usr/bin/env python3
"""Scans the newest release of mongod and mongod-entrypoint with Grype, x86_64.

Writes the README table and docs/security-status.md. MongoDB is matched through the package SBOM
and vex/, its bundled libraries through the sbom.json in the MongoDB source of that release.
Needs Docker and a signed in gh. Usage: ./rescan.py OUT [--issues FILE]
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent
REPO = os.environ.get("GITHUB_REPOSITORY", "Jaturu/mongodb-wolfi")
SCANNERS = os.environ.get("SCANNERS", "ghcr.io/jaturu/scanners:latest")
COLUMNS = ("Critical", "High", "Medium", "Low")
RANK = {name: i for i, name in enumerate((*COLUMNS, "Negligible", "Unknown"))}
MARKERS = ("<!-- security-table:start -->", "<!-- security-table:end -->")
SOURCE = re.compile(r"github\.com(?:/|%2F)mongodb(?:/|%2F)mongo(?:/|%2F)archive(?:/|%2F)([0-9a-f]{40})")


def run(*cmd: str) -> str:
    return subprocess.run(cmd, check=True, stdout=subprocess.PIPE, text=True).stdout


def newest(tags: list[str]) -> dict[str, str]:
    """The newest release tag per package. gh lists releases newest first."""
    found: dict[str, str] = {}
    for tag in tags:
        if match := re.match(r"v(\d+\.\d+)\.", tag):
            found.setdefault(f"mongod-{match[1]}", tag)
        elif tag.startswith("mongod-entrypoint-v"):
            found.setdefault("mongod-entrypoint", tag)
    return dict(sorted(found.items()))


def shipped(sbom: dict) -> dict:
    """MongoDB's component list without MongoDB itself and what it marks as not shipped."""
    parts = [c for c in sbom["components"] if c.get("scope") != "excluded"]
    keep = {k: sbom[k] for k in ("bomFormat", "specVersion", "version") if k in sbom}
    return {**keep, "components": parts}


def grype(out: Path, target: str, name: str, *extra: str) -> dict:
    run("docker", "run", "--rm", "--user", f"{os.getuid()}:{os.getgid()}", "-e", "HOME=/tmp",
        "-v", f"{out}:/out", "--entrypoint", "grype", SCANNERS, target, *extra,
        "--output", "json", "--file", f"/out/{name}.json")
    return json.loads((out / f"{name}.json").read_text())


def findings(doc: dict, key: str = "matches") -> list[dict]:
    """One entry per CVE, with every package it was found in."""
    merged: dict[str, dict] = {}
    for match in doc.get(key) or []:
        vuln, artifact = match["vulnerability"], match["artifact"]
        severity = vuln.get("severity") or "Unknown"
        entry = merged.setdefault(
            vuln["id"], {"id": vuln["id"], "severity": severity, "packages": [], "fix": ""})
        if RANK.get(severity, 9) < RANK.get(entry["severity"], 9):
            entry["severity"] = severity
        label = f"{artifact['name']} {artifact['version']}"
        if label not in entry["packages"]:
            entry["packages"].append(label)
        entry["fix"] = entry["fix"] or ", ".join((vuln.get("fix") or {}).get("versions") or [])
    return sorted(merged.values(), key=lambda e: (RANK.get(e["severity"], 9), e["id"]))


def scan(out: Path) -> list[dict]:
    """One row per package: its own findings, the VEX exceptions and its bundled libraries' matches."""
    tags = run("gh", "api", f"repos/{REPO}/releases?per_page=100",
               "--jq", ".[] | select(.draft | not) | .tag_name").split()
    rows = []
    for package, tag in newest(tags).items():
        work = out / package
        shutil.rmtree(work, ignore_errors=True)
        work.mkdir(parents=True)
        entrypoint = package == "mongod-entrypoint"
        pattern = "*.x86_64.apk" if entrypoint else "*.x86_64.spdx.json"
        run("gh", "release", "download", tag, "--repo", REPO, "--pattern", pattern, "--dir", str(work))
        file = next(work.iterdir())
        version = tag.rpartition("v")[2]
        if entrypoint:
            run("tar", "-xzf", str(file), "-C", str(work), "--warning=no-unknown-keyword", "usr/bin")
            doc = grype(out, f"dir:/out/{package}/usr/bin", package)
            rows.append({"package": package, "version": version, "own": findings(doc), "vex": [],
                         "bundled": None})
            continue
        shutil.copy(ROOT / "vex/mongod.openvex.json", out / "vex.json")
        doc = grype(out, f"sbom:/out/{package}/{file.name}", package, "--vex", "/out/vex.json")
        own, vex = findings(doc), findings(doc, "ignoredMatches")
        commit = SOURCE.search(file.read_text())
        if not commit:
            raise SystemExit(f"{file.name} does not name the MongoDB source commit")
        url = f"https://raw.githubusercontent.com/mongodb/mongo/{commit[1]}/sbom.json"
        with urllib.request.urlopen(url, timeout=60) as response:
            (work / "bundled.cdx.json").write_text(json.dumps(shipped(json.load(response))))
        doc = grype(out, f"sbom:/out/{package}/bundled.cdx.json", f"{package}-bundled")
        rows.append({"package": package, "version": version, "own": own, "vex": vex,
                     "bundled": findings(doc)})
    return rows


def library(package: str) -> str:
    """A component's short name and version, such as ICU4C 57.1."""
    name, _, version = package.rpartition(" ")
    return f"{name.partition(' - ')[0].rpartition('/')[2]} {version}"


def count(items: list[dict]) -> list[int]:
    return [sum(i["severity"] == c for i in items) for c in COLUMNS]


def counts(items: list[dict]) -> str:
    return " | ".join(map(str, count(items)))


def where(row: dict) -> str:
    """Which part of the package the counts come from, linked to its findings."""
    parts = ["the program itself"] if row["own"] else []
    if row["bundled"]:
        # GitHub drops the dots from a heading's anchor.
        link = f"docs/security-status.md#{row['package'].replace('.', '')}"
        parts.append(f"[bundled libraries]({link}), possible matches not reviewed")
    return "In " + " and ".join(parts) if parts else "None found"


def table(rows: list[dict], day: str) -> str:
    out = ["| Package | " + " | ".join(COLUMNS) + " | Where |", "|---|" + "---|" * (len(COLUMNS) + 1)]
    for row in rows:
        own = {i["id"] for i in row["own"]}
        items = row["own"] + [i for i in row["bundled"] or [] if i["id"] not in own]
        out.append(f"| {row['package']} {row['version']} | {counts(items)} | {where(row)} |")
    out += ["", f"Known vulnerabilities for x86_64 found by Grype on {day}. Each CVE counts once per "
            "package. Re-scanned daily. [Full findings](docs/security-status.md)."]
    return "\n".join(out)


def libraries(items: list[dict]) -> list[str]:
    """The counts per library, then every match grouped by library."""
    groups: dict[str, list[dict]] = {}
    for item in items:
        for package in item["packages"]:
            groups.setdefault(library(package), []).append(item)
    order = sorted(groups.items(), key=lambda g: ([-n for n in count(g[1])], g[0]))
    out = ["| Library | " + " | ".join(COLUMNS) + " |", "|---|" + "---|" * len(COLUMNS)]
    out += [f"| {name} | {counts(found)} |" for name, found in order]
    out += [f"| **Total** | {counts(items)} |", "",
            "| Library | CVE | Severity | Fixed in |", "|---|---|---|---|"]
    out += [f"| {name} | {i['id']} | {i['severity']} | {i['fix'] or 'No fix listed'} |"
            for name, found in order for i in found]
    return out


def status(rows: list[dict], day: str) -> str:
    out = ["# Security status", "", f"Grype scanned the newest release of each package on {day}, "
           "x86_64. rescan.yml rewrites this page daily.", ""]
    for row in rows:
        out += [f"## {row['package']}", "", f"Version {row['version']}.", ""]
        if row["bundled"] is not None:
            out += ["### MongoDB itself", "", "Matched by MongoDB's version. This does not look at the "
                    "libraries compiled into `mongod`.", ""]
        if row["own"]:
            out += ["| CVE | Severity | Found in | Fixed in |", "|---|---|---|---|"]
            out += [f"| {i['id']} | {i['severity']} | {', '.join(i['packages'])} "
                    f"| {i['fix'] or 'No fix listed'} |" for i in row["own"]]
        else:
            out.append("None found.")
        if row["vex"]:
            out += ["", "Not affected according to `vex/`, not counted: "
                    + ", ".join(v["id"] for v in row["vex"]) + "."]
        out.append("")
        if row["bundled"] is not None:
            out += ["### Bundled libraries", "", "Matched by the library versions MongoDB lists with its "
                    "source. These are possible matches and nobody has reviewed them. MongoDB may have "
                    "patched a library without changing its version. `mongod` may not use the affected "
                    "code.", ""]
            out += libraries(row["bundled"]) if row["bundled"] else ["None found."]
            out.append("")
    return "\n".join(out)


def issues(rows: list[dict]) -> list[dict]:
    """Fixable High and Critical findings, except the library matches nobody has reviewed."""
    return [{"title": f"{i['id']} in {row['package']}",
             "body": f"The rescan found {i['id']} ({i['severity']}) in {', '.join(i['packages'])}.\n\n"
                     f"Fixed in {i['fix']}.\n\nThis issue closes itself once a rescan no longer finds it."}
            for row in rows
            for i in row["own"] if i["severity"] in ("Critical", "High") and i["fix"]]


def replace_block(text: str, block: str) -> str:
    start, end = text.find(MARKERS[0]), text.find(MARKERS[1])
    if start < 0 or end < start:
        raise SystemExit("README security table markers not found")
    return text[: start + len(MARKERS[0])] + "\n" + block + "\n" + text[end:]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--issues", type=Path)
    args = parser.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    rows, day = scan(out), datetime.now(timezone.utc).strftime("%Y-%m-%d")
    if not rows:
        raise SystemExit("no releases found")
    readme = ROOT / "README.md"
    readme.write_text(replace_block(readme.read_text(), table(rows, day)))
    (ROOT / "docs/security-status.md").write_text(status(rows, day))
    if args.issues:
        args.issues.write_text(json.dumps(issues(rows), indent=2) + "\n")


if __name__ == "__main__":
    main()
