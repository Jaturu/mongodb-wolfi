# mongodb-wolfi

MongoDB 8.0 (`mongod` only) built from source as a [Wolfi](https://wolfi.dev) apk with
[melange](https://github.com/chainguard-dev/melange). Container images and a Helm chart that use
this package live in [mongodb-wolfi-docker](https://github.com/Jaturu/mongodb-wolfi-docker).

MongoDB publishes no musl or Alpine build, and the official `mongo` image carries the shell, the
database tools and an Ubuntu base. This package carries `mongod` alone, built with Wolfi's `gcc-11`
and linked against Wolfi's glibc, libstdc++, OpenSSL 4.0 and libcurl.

## What is here

| Path | Purpose |
| --- | --- |
| `mongod-8.0.yaml` | melange recipe |
| `mongod-8.0/*.patch` | the three patches the build needs on Wolfi |
| `build.sh` | builds the package exactly as CI does and records its hashes |
| `docs/BUILD.md` | how the build works, every decision, patch and flag, and how to check a package |
| `.github/workflows/build.yml` | CI build for x86_64 and aarch64 |

## Build it

Needs Docker and about 24 GB of RAM at the default 12 parallel jobs. Lower `MONGO_JOBS` on
smaller machines. The job count does not change the output.

```sh
git clone https://github.com/Jaturu/mongodb-wolfi && cd mongodb-wolfi
./build.sh x86_64          # or aarch64, on an aarch64 machine
cat packages/x86_64/SHA256SUMS
```

`build.sh --verify <SHA256SUMS>` builds and then compares the result with a published
`SHA256SUMS`. The package's data section and `mongod` must match. The apk file as a whole carries
the project's signature, so it cannot match a rebuild.

## In short

- MongoDB's Bazel build downloads a prebuilt GCC 11 toolchain picked by host distro. Wolfi is not
  on that list, so `0001` makes Bazel use Wolfi's `gcc-11` and binutils instead.
- `0002` removes enterprise module labels that the community source tree still references.
- `0003` updates `mongod`'s TLS code for OpenSSL 4.0, Wolfi's current OpenSSL.
- Every input is pinned: the source by commit and sha256, MongoDB's Bazel binary by sha256, and
  every build package by exact version. Bazel downloads its dependencies in one step, and the
  compile then runs with downloads disabled.

## Scanning

The package carries the CPE `cpe:2.3:a:mongodb:mongodb`, and apko copies it into an image's SBOM.
Grype matches `mongod` against NVD only when it scans that SBOM (`grype sbom:<file>`). A plain
image scan matches apk packages against Wolfi's security feed, which has no entry for this
package.

## License

The recipe, scripts and workflow are under the Apache License 2.0 in `LICENSE`. The patches in
`mongod-8.0/` modify MongoDB source and are under MongoDB's own license, the Server Side Public
License (SSPL) v1. The built package includes MongoDB's license text.
