# Decisions

The choices behind this project, each with its reason. `docs/BUILD.md` has the technical detail.

## Scope

| Area | Decision |
| --- | --- |
| Deliverable | The `mongod-8.0` and `mongod-9.0` apks, their tests and their test results. The free Wolfi repository has no mongod package, and Chainguard's mongod packages are paid. |
| Audience | Wolfi, Chainguard image and apko users. The apk is built against glibc, so it does not install on Alpine or other musl based apk distributions. |
| Version lines | MongoDB 8.0 and 9.0, one package per line and one package release per upstream tag of that line. The lines share this repository, its scripts and workflows. What differs between them lives in each line's recipe, patches and `tests/<package>/` folder, so the scripts take the package name and have no version branches. |
| mongosh | A separate `mongosh` package built from source, since Wolfi has none. Its optional client side field level encryption module is left out, because it needs a libmongocrypt package Wolfi does not have. |
| Images | Optional extras, built in the separate `wolfi-images` repository from the published apk repository. |

## Build

| Area | Decision |
| --- | --- |
| Compiler | The GCC major version MongoDB tests each line with: Wolfi `gcc-11` for 8.0 and `gcc-14` for 9.0. Chainguard's 9.0 package uses the same gcc-14. |
| Linker | Wolfi `lld-23`. |
| OpenSSL | OpenSSL 4.0 with a patch to mongod's TLS code, so only one OpenSSL is loaded in the process. Chainguard's public build history shows the same approach for 8.3 and 9.0. |
| HTTP client | On, linked against Wolfi's libcurl, so OCSP works as it does upstream. |
| Bazel | MongoDB's own Bazel binary, fetched by URL and pinned sha256, run directly. The `tools/bazel` wrapper never runs, so nothing contacts MongoDB's remote build services or installs unpinned Python packages. |
| Build environment | Every build package is pinned to an exact version. Each bump is a reviewed pull request. |
| Debug info | Off. melange's `strip -g` keeps the symbol table, so crash logs still show symbol names. This matches Wolfi's convention and Chainguard's mongod. |
| Package name | `mongod-<line>`, such as `mongod-9.0`, providing `mongod`. |

## Reproducibility

| Area | Decision |
| --- | --- |
| Inputs | The source is the GitHub archive of the tag's commit, pinned by sha256. Bazel's dependencies are checked against the hashes in the source tree, and the compile runs with downloads disabled. |
| Timestamps | `SOURCE_DATE_EPOCH` is the commit date of the source tag. |
| Proof | Two independent CI builds of 8.0.38 produced identical bytes on both architectures. That was a one time check, not repeated for 9.0. Each release is built once, and anyone can rebuild with `build.sh --verify` and compare against the published hashes. |
| Inputs archive | Each release's build packages, sources and Bazel repository cache are archived on GHCR by digest and signed, so a release can be rebuilt after upstream removes what it used. |
| Architectures | x86_64 and aarch64, each built natively on GitHub's hosted runners. No cross compiling or emulation. |

## Tests

| Area | Decision |
| --- | --- |
| Tiers | Smoke runs first and gates the release tier. The release tier gates publishing. Extended runs after publishing and never gates it. A failure opens an issue. |
| Smoke | melange test, all unit tests, resmoke core, ssl, ssl_x509, ssl_special and ocsp. |
| Release | dbtest, the integration tests, replica_sets, aggregation, change_streams, core_txns, json_schema, auth, decimal, disk_wiredtiger, read_only, failpoints, no_passthrough_with_mongod, parallel, slow1, libunwind and several passthrough suites. |
| Extended | sharding, no_passthrough, the concurrency suites, the stepdown and kill primary passthroughs and the sharded collection passthroughs. A suite may move between tiers once its run time is known. |
| Order | Tests run after the build, not alongside it. |
| Results | Published with every release. |
| Known exceptions | Tests expected to fail for this build are listed in `tests/<package>/known-exceptions.yml`, each with its reason. |
| Test fixes | Fixes to upstream tests live in `tests/<package>/patches/` and are applied only when testing. The recipe and mongod are never changed for a test. |

## Publishing

| Area | Decision |
| --- | --- |
| apk repository | GitHub Pages, with the newest 5 releases of each package. Each GitHub release also carries the apks, SBOMs, hashes and test results. |
| Signing | One long lived project key, held as a CI secret. Packages are re-signed with it only after the smoke and release tiers pass. |
| Provenance | GitHub build provenance attestations cover every published apk. |
| Updates | A daily workflow opens a pull request for a new tag of each MongoDB line, a new mongosh tag, or newer pinned Wolfi build packages. Nothing is released without a reviewed merge. |
| CVE tracking | The newest release of each package is rescanned daily. Findings never block a release. A fixable High or Critical CVE in MongoDB or mongod-entrypoint opens an issue. Version matches in mongod's bundled libraries are listed without review and open no issue. |
| Compatibility check | No scheduled check of the published apk on the current wolfi-base for now. |

## Images

Built in `wolfi-images`.

| Area | Decision |
| --- | --- |
| When | Only when a package is released, when the image configuration changes, or as an exception for a serious CVE in the base packages. Never on a daily schedule. |
| How | apko, from packages.wolfi.dev plus this project's apk repository. |
| Tags | Fixed: `8.0.38-r0-20261203`, the UTC build date. Moving: `8.0.38-r0` and `8.0`, which follow the newest build. Each MongoDB line has its own tags, such as `9.0`. |
| Variants | No suffix is minimal: mongod and its libraries, with no shell and no apk. `-dev` adds busybox and apk-tools, following Chainguard's convention. |
| Root user | `mongod-entrypoint`, a small Go program packaged here, creates the root user on the first start from `MONGO_INITDB_ROOT_USERNAME` and `MONGO_INITDB_ROOT_PASSWORD` and then turns on `--auth`, as the official image does. It needs no shell, so the minimal image keeps none. |
| Client image | A separate `mongosh` image with mongosh and Wolfi's mongo-tools, tagged by mongosh's own version. |
| CVE tracking | Each image's SBOM is rescanned on a schedule. A new fixable High or Critical finding opens an issue and can trigger an exception rebuild. |
