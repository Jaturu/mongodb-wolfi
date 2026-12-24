# mongodb-wolfi

[![Rescanned](https://img.shields.io/github/last-commit/Jaturu/mongodb-wolfi/main?path=docs%2Fsecurity-status.md&label=rescanned)](docs/security-status.md)
[![Provenance](https://img.shields.io/badge/provenance-GitHub%20attestation-blue)](#install)

MongoDB 8.0 and 9.0 (`mongod`) and the MongoDB Shell (`mongosh`) built from source as
[Wolfi](https://wolfi.dev) apks with [melange](https://github.com/chainguard-dev/melange), tested
with MongoDB's own tests on every release, and published as a signed apk repository. Container
images and a Helm chart that use these packages live in
[wolfi-images](https://github.com/Jaturu/wolfi-images).

MongoDB publishes no Wolfi build, and the official `mongo` image carries the shell, the database
tools and an Ubuntu base. These packages carry `mongod` alone, built with Wolfi's GCC (`gcc-11`
for 8.0, `gcc-14` for 9.0) and linked against Wolfi's glibc, libstdc++, OpenSSL 4.0 and libcurl. It is for Wolfi and images
built from Wolfi packages. It is glibc based, so it does not install on Alpine or other musl
distributions.

## Install

On a Wolfi based image:

```Dockerfile
FROM cgr.dev/chainguard/wolfi-base
ADD https://jaturu.github.io/mongodb-wolfi/mongodb-wolfi.rsa.pub /etc/apk/keys/
RUN echo https://jaturu.github.io/mongodb-wolfi >> /etc/apk/repositories && apk add --no-cache mongod-8.0
```

`mongod-9.0` installs MongoDB 9.0 the same way. Each MongoDB line is its own package, so an
upgrade between lines is a deliberate change of package name.

`apk add mongosh` installs the shell the same way, and `apk add mongod-entrypoint` the
container entrypoint described below. MongoDB's database tools (mongodump, mongorestore and the
rest) are already in Wolfi as `mongo-tools`.

The key's sha256 is `bc92fbeb8b4aaad2165fc94fe38fb9fc7b86a04bddc50deca87df1bd6976c0b4`. With
apko, add the repository URL and the key to `contents.repositories` and `contents.keyring`.

Every release also has the apks, their SBOMs, `SHA256SUMS`, the public key and the test results
on the [releases page](https://github.com/Jaturu/mongodb-wolfi/releases). Check an apk's
provenance with `gh attestation verify <apk> --repo Jaturu/mongodb-wolfi`.

## Container images

[wolfi-images](https://github.com/Jaturu/wolfi-images) builds images from these
packages with apko, for x86_64 and aarch64:

| Image | Example tags | Contents |
| --- | --- | --- |
| `ghcr.io/jaturu/mongod` | `8.0.38-r0-20261203`, `8.0.38-r0`, `8.0`, `9.0` | mongod, `mongod-entrypoint` and the libraries they need. No shell, no package manager. Runs as uid 999 with data in `/data/db` |
| `ghcr.io/jaturu/mongosh` | `2.14.3-r0-20261201`, `2.14.3-r0`, `2.14` | mongosh and Wolfi's `mongo-tools`, no server. The entrypoint is `mongosh` |

Each tag also has a `-dev` variant that adds busybox and apk-tools. A tag ending in a date is the
UTC day of that build and never moves. The others follow the newest build. Pin a dated tag or a
digest when the image must not change.

```sh
docker pull ghcr.io/jaturu/mongod:8.0
docker run -d -p 27017:27017 -v mongo-data:/data/db \
  -v "$PWD/root-password:/run/secrets/mongo-root:ro" \
  -e MONGO_INITDB_ROOT_USERNAME=admin -e MONGO_INITDB_ROOT_PASSWORD_FILE=/run/secrets/mongo-root \
  ghcr.io/jaturu/mongod:8.0
docker run --rm -it --network host ghcr.io/jaturu/mongosh:2.14 mongodb://admin@localhost:27017
```

With `MONGO_INITDB_ROOT_USERNAME` and `MONGO_INITDB_ROOT_PASSWORD`, or their `_FILE` variants,
the first start on an empty data directory creates that user with the `root` role, and every
start with them set adds `--auth`. Without them mongod runs without access control. Arguments
replace the default `--bind_ip_all --dbpath /data/db`. The images repository's README covers
signature checks, the build schedule and a Helm chart.

## What is here

| Path | Purpose |
| --- | --- |
| `mongod-<line>.yaml` | melange recipe for one MongoDB line, `mongod-8.0.yaml` and `mongod-9.0.yaml` |
| `mongod-<line>/*.patch` | the patches that line needs on Wolfi |
| `mongosh.yaml` | melange recipe for mongosh |
| `mongod-entrypoint.yaml`, `mongod-entrypoint/` | melange recipe and Go source of the container entrypoint that creates the root user |
| `build.sh` | builds a package exactly as CI does and records its hashes, `--package mongod-9.0` or `--package mongosh` for the others |
| `test.sh` | runs MongoDB's unit tests and resmoke suites against a mongod build |
| `test-mongosh.sh` | runs mongosh's own smoke tests and uses it against mongod |
| `test-mongod-entrypoint.sh` | checks root user creation and access control in the mongod image |
| `tests/<package>/tiers.yml` | which tests run in the smoke, release and extended tiers |
| `tests/<package>/known-exceptions.yml` | tests expected to fail for that build, each with its reason |
| `tests/<package>/patches/` | fixes to upstream tests, applied only when testing |
| `inputs.sh` | collects a build's downloads for the inputs archive on GHCR, run by `inputs.yml` after each release |
| `watch.py` | finds new upstream tags and newer Wolfi build packages, run daily by `watch.yml` to open pull requests |
| `rescan.py` | scans the released packages and updates the table below and `docs/security-status.md`, run daily by `rescan.yml` |
| `publish.sh` | signs tested packages and lays out the release and apk repository |
| `docs/BUILD.md` | how the build works, every decision, patch and flag, and how to check a package |
| `docs/DECISIONS.md` | the project's choices, each with its reason |
| `mongodb-wolfi.rsa.pub` | the public key that signs the published packages |
| `vex/` | OpenVEX statements with the reasons a CVE does or does not apply: one file for MongoDB itself, one for its bundled libraries |
| `.github/workflows/` | `release.yml` builds, tests and publishes mongod, `package.yml` does the same for mongosh or mongod-entrypoint. `build.yml` and `test.yml` also run alone |

## Build it

Needs Docker and about 24 GB of RAM at the default 12 parallel jobs. Lower `MONGO_JOBS` on
smaller machines. The job count does not change the output.

```sh
git clone https://github.com/Jaturu/mongodb-wolfi && cd mongodb-wolfi
./build.sh x86_64          # mongod-8.0. Or aarch64, on an aarch64 machine
./build.sh --package mongod-9.0 x86_64
cat packages/x86_64/SHA256SUMS
```

`build.sh --verify <SHA256SUMS>` builds and then compares the result with a published
`SHA256SUMS`. The package's data section and `mongod` must match. The apk file as a whole carries
the project's signature, so it cannot match a rebuild. `docs/BUILD.md` section 8 has the details.

## In short

- MongoDB's Bazel build downloads a prebuilt GCC toolchain picked by host distro. Wolfi is not
  on that list. For 8.0, `0001` makes Bazel use Wolfi's `gcc-11` and binutils instead. 9.0 has a
  native toolchain setting, so the recipe points it at Wolfi's `gcc-14` without a patch.
- 8.0's `0002` removes enterprise module labels that the community source tree still references.
- An OpenSSL 4.0 patch updates `mongod`'s TLS code for Wolfi's current OpenSSL. 9.0 has a second
  one for the gRPC library it bundles.
- A hash seed patch fixes Python's hash seed for MongoDB's code generators, which makes the
  build reproducible.
- Every input is pinned: the source by commit and sha256, MongoDB's Bazel binary by sha256, and
  every build package by exact version. Bazel downloads its dependencies in one step, and the
  compile then runs with downloads disabled.
- A release is published only after the smoke and release test tiers pass on both architectures.

## Security

A daily rescan checks the newest release of each package with Grype. It looks at three things:

- MongoDB itself is matched against NVD by its version. `vex/mongod.openvex.json` lists the
  matches that do not apply, each with its reason.
- The libraries compiled into `mongod` are matched by the versions in the component list MongoDB
  ships with its source. A match is only possible until it is reviewed. MongoDB may have patched a
  library without changing its version. `mongod` may not use the affected code. `vex/mongod-libraries.openvex.json`
  has the verdict and reason for each reviewed match. A new MongoDB version needs a new review.
- `mongod-entrypoint` is scanned as a Go program.

mongosh is not in the table because its package does not list the npm modules bundled into it.
Libraries that come from Wolfi packages, such as OpenSSL, are not part of these packages.

<!-- security-table:start -->
| Package | Critical | High | Medium | Low | Where |
|---|---|---|---|---|---|
| mongod-8.0 8.0.40-r0 | 0 | 0 | 18 | 4 | In [bundled libraries](docs/security-status.md#mongod-80): 22 not reviewed |
| mongod-9.0 9.0.9-r0 | 0 | 1 | 22 | 3 | In [bundled libraries](docs/security-status.md#mongod-90): 1 confirmed, 25 not reviewed |
| mongod-entrypoint 0.1.0-r0 | 0 | 0 | 0 | 0 | None found |

Known vulnerabilities for x86_64 found by Grype on 2026-12-24. Each CVE counts once per package. Library CVEs that a review ruled out are not counted. The [full findings](docs/security-status.md) list them with the reasons. Re-scanned daily.
<!-- security-table:end -->

A fixable High or Critical CVE opens an issue if it is in MongoDB, in `mongod-entrypoint` or in a
library where the review confirmed it. `./rescan.py out` runs the same scan locally and needs
Docker and a signed in gh.

To scan an image that contains `mongod`, scan its SBOM with `grype sbom:<file>`. The package
carries the CPE `cpe:2.3:a:mongodb:mongodb` and apko copies it into the image's SBOM. A plain image
scan matches apk packages against Wolfi's security feed, which has no entry for this package.

## License

The recipe, scripts and workflows are under the Apache License 2.0 in `LICENSE`. The patches in
`mongod-8.0/`, `mongod-9.0/` and `tests/*/patches/` modify MongoDB source and are under MongoDB's own license, the
Server Side Public License (SSPL) v1. The built package includes MongoDB's license text.
