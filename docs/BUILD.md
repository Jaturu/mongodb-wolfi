# Building mongod 8.0 for Wolfi

This document records how `mongod` 8.0 is built for Wolfi in this repository: how MongoDB's own
build works, what the reference build by Chainguard does, the decisions taken and why, every patch
and flag, and the problems hit along the way. The goal is that a reader can rebuild the package from
this document alone and check that the result matches the published one.

Where something has not been done yet, it is marked **Not yet done**.

## 1. Scope

- One package, `mongod-8.0`, containing the `mongod` server binary only. No `mongos`, no shell, no
  database tools.
- Source: MongoDB community edition, tag `r8.0.38` (commit
  `11d6674e73e4b36060314e68d7a12656d6a12aab`). The package tracks 8.0.x patch releases.
- Architectures: x86_64 and aarch64, each built natively on its own architecture.
- The container image and Helm chart live in a separate repository that installs this package.

MongoDB 8.0 was chosen over the newer 8.1 to 8.3 minor releases because it is MongoDB's
long-support major release and because the main consumer, Omada Software Controller 6.3, ships
MongoDB Java driver 4.7.2. MongoDB's driver compatibility table lists driver 4.7 as working with
server 8.0 (without full support for new features) and fully supported only through server 6.0.

## 2. How MongoDB 8.0 builds upstream

The 8.0 branch builds with Bazel only, as of the 8.0.3x patch releases. What follows was read from
the `r8.0.38` source tree.

### 2.1 Bazel binary

- `.bazelversion` names a MongoDB build of Bazel, `7.5.0-mongo_9ea3a8ad9f`.
- `.bazeliskrc` points bazelisk at MongoDB's S3 bucket,
  `https://mdb-build-public.s3.amazonaws.com/bazel_binary_waterfall_builds/9ea3a8ad9ffc29090d93780658c3ec19e75d9f17`.
  The binaries sit under `7.5.0-mongo_9ea3a8ad9f/bazel-7.5.0-mongo_9ea3a8ad9f-linux-x86_64` and
  `...-linux-arm64`.
- `buildscripts/install_bazel.py` downloads bazelisk and buildozer into `~/.local/bin` without
  checking either against a pinned hash, and MongoDB publishes no checksums for its Bazel binaries.
  The sha256 values pinned in the recipe are the ones observed on 2026-11-29.

### 2.2 The `tools/bazel` wrapper

When bazelisk finds `tools/bazel` in the workspace, it runs that script instead of Bazel. The
script and `bazel/wrapper_hook/` do several things before calling the real Bazel:

- install the Python packages `retry` and `gitpython` through a Bazel build of `@poetry//...`
- generate `BUILD.bazel` files with filegroups such as `install-mongod`. These targets do not
  exist in the source tree.
- check for the enterprise module at `src/mongo/db/modules/enterprise`. When it is missing, the
  wrapper appends `--build_enterprise=False --config=local`.
- set up authentication for MongoDB's remote execution service (EngFlow) and write a workstation
  bazelrc used for build telemetry.
- write `.bazelrc.bazelisk` with `common --//bazel/config:running_through_bazelisk`. Without that
  flag, many targets fail analysis with "This repository must be built through bazelisk".

`.bazelrc` enables MongoDB's remote execution and remote cache by default. Outside MongoDB's
network, those calls fail TLS verification and the build falls back to local execution.
`--config=local` blanks the remote executor, remote cache and build event service endpoints.

This build does not use bazelisk or the wrapper. It runs the pinned Bazel binary directly, sets
`running_through_bazelisk` itself, and builds `//src/mongo/db:mongod`, the real target behind
`install-mongod`. None of the wrapper's Python packages are needed to build `mongod`.

### 2.3 Toolchain

- `bazel/toolchains/cc/mongo_linux/mongo_toolchain.bzl` downloads a prebuilt "v4" toolchain:
  GCC 11.3 and LLVM 12, built by MongoDB for one specific distro.
- The download is chosen by host distro. `get_host_distro_major_version` in `bazel/utils.bzl`
  maps `/etc/os-release` to a key such as `ubuntu22` or `rhel9`, and
  `mongo_toolchain_version_v4.bzl` maps `<distro>_<arch>` to a tarball and sha256.
- An unknown distro gets a no-op toolchain, and the build then fails with
  `No matching toolchains found for types @@bazel_tools//tools/cpp:toolchain_type`.
- A "v5" toolchain (GCC 14.2) is also defined, but 8.0 only uses it for one internal config.
- A prebuilt gdb is downloaded the same way and is a dependency of the `mongod_with_debug` target.

### 2.4 Configs that matter

| Config or flag | Effect |
| --- | --- |
| default | `-c fastbuild`, `opt=off`, compiler type clang |
| `--config=opt` | `-c opt`, `opt=on` (GCC `-O2`), compiler type gcc, linker auto (lld), debug symbols on, fission on, enterprise on |
| `--config=local` | no remote execution, cache or build event upload |
| `--//bazel/config:release=True` | release code paths. Part of `release-binary`, which also adds `--stamp` |
| `--define=MONGO_VERSION=...` | version string. The tag's `.bazelrc.target_mongo_version` can lag the tag (8.0.35 in `r8.0.38`) |
| `--build_enterprise=False` | community build |
| `--http_client=False` | compiles out the libcurl based HTTP client |
| `--disable_warnings_as_errors=True` | warnings are not fatal |

### 2.5 What the HTTP client is used for

In a community `mongod` 8.0, outgoing HTTP requests through libcurl are made only for:

- OCSP: fetching certificate revocation status from a certificate's OCSP responder, for stapling
  and for checking peer certificates.
- `__rest` expansion in the config file: reading a config value from an HTTPS URL at startup.

Other users of `HttpClient` in the source are client side (AWS and OIDC authentication in drivers
and the shell), enterprise only (OIDC key fetching) or test commands.

## 3. Reference build: Chainguard

Chainguard publishes `mongod` packages built on Wolfi in its own package repository. The recipes
are private, so the facts below come from public artifacts. Anyone can repeat these checks.

### 3.1 From the binary and SBOM in `cgr.dev/chainguard/mongodb:latest`

Checked on 2026-11-29 against `mongod-9.0` 9.0.8-r3, built 2026-11-18:

```sh
docker create --name cgm cgr.dev/chainguard/mongodb:latest
docker export cgm | tar -x -C ./cg
readelf -p .comment ./cg/usr/bin/mongod        # compiler and linker
readelf -d ./cg/usr/bin/mongod | grep NEEDED  # shared libraries
readelf -S -W ./cg/usr/bin/mongod | grep -E '\.symtab|\.debug_'
docker run --rm --entrypoint /usr/bin/mongod cgr.dev/chainguard/mongodb:latest --version
ls ./cg/var/lib/db/sbom/                        # per-package SPDX SBOMs
```

| Property | Value |
| --- | --- |
| Compiler | `GCC: (Wolfi 14.4.0-r2) 14.4.0`, the Wolfi `gcc-14` package |
| Linker | `LLD 23.1.6` |
| C++ runtime | Wolfi libstdc++ 16.2 (shared) |
| OpenSSL | 4.0.3 (`libssl.so.4`, `libcrypto.so.4`) |
| libcurl | yes, `libcurl.so.4` |
| Allocator | tcmalloc-google |
| gitVersion | `nogitversion` |
| Debug info | none |
| Symbol table | kept (`.symtab` present) |
| Source in SBOM | `https://github.com/mongodb/mongo/archive/<commit>.tar.gz` for tag `r9.0.8` |
| Recipe in SBOM | `mongod-9.0.yaml` in a private Chainguard repository |

MongoDB's toolchain for 9.0 is GCC 14.2. Chainguard uses the Wolfi GCC package with the same major
version as the upstream toolchain, built from source inside Wolfi, instead of MongoDB's prebuilt
toolchain.

### 3.2 From the image's public lock history

The public repository `chainguard-images/images` keeps `images/mongodb/locked_config.json`, which
lists the exact package versions in each build of the free `latest` tag. Its git history since
April 2026 shows:

| Period | mongod package | OpenSSL | libcurl |
| --- | --- | --- | --- |
| April to September 2026 | 8.2, then 8.3 | 3.6 (`libssl3`) | yes, built against OpenSSL 3.6 |
| From 2026-10-10 | 8.3.11 and later, then 9.0 | 4.0 only | yes, built against OpenSSL 4.0 |

Chainguard always ships one OpenSSL and always links libcurl. When Wolfi moved to OpenSSL 4.0,
the `mongod` package moved with it.

Upstream `r8.3.13` and `r9.0.8` still call `ERR_remove_state` in
`src/mongo/util/net/openssl_init.cpp` without a version guard. That function was removed in OpenSSL
4.0, so those releases do not build against OpenSSL 4.0 unmodified. Chainguard therefore carries
its own patch for OpenSSL 4.0. Its 8.0 tags (up to 8.0.38) are not public, so the same is assumed,
not seen, for 8.0.

Note: the package name `libcurl-openssl4` means libcurl's soname version 4 with the OpenSSL
backend. The 4 is not the OpenSSL version.

## 4. Decisions

| Decision | Choice | Reason |
| --- | --- | --- |
| Compiler | Wolfi `gcc-11` (11.5.0) | Same major version MongoDB tests 8.0 with (11.3). Same rule Chainguard follows for 9.0. Built from source in Wolfi |
| Linker | Wolfi `lld-23` | What the opt config selects. Matches Chainguard. Wolfi binutils has no gold |
| OpenSSL | 4.0, with a patch to MongoDB's TLS code | One OpenSSL in the process, as Chainguard. No pin to OpenSSL 3.6, which Wolfi will drop |
| HTTP client | on, linked against Wolfi's libcurl | OCSP and `__rest` work, matches upstream and Chainguard |
| Release flag | `--//bazel/config:release=True`, no `--stamp` | Release code paths without build time or git hash in the binary |
| Debug info | off | As Chainguard |
| Strip | melange `strip` pipeline (`strip -g`) | Wolfi convention. Keeps the symbol table so crash stack traces stay readable. Matches Chainguard |
| Reproducibility | two independent builds must produce identical `mongod` and apk data hashes | A mismatch blocks the release until each difference is explained |
| Upstream tests | run on every release | They are the only check on the toolchain change and on the TLS patch |
| Package name | `mongod-8.0` | Matches Chainguard's naming |
| Repository layout | packages here, image and chart in a separate repository | Image rebuilds take a minute and pick up library fixes. Package rebuilds take hours |
| Package hosting | signed apk repository on GitHub Pages, plus release assets | Usable directly as an apko or `apk add` repository |
| Package signing | one long-lived melange RSA key | Users pin the public key, so it must stay stable |
| Build inputs archive | the exact build apks (still signed by Wolfi) and the Bazel repository cache, on GHCR by digest | Each part checks itself without trusting this project. Upstream copies can disappear |
| Rebuild triggers | each new 8.0.x tag and each reviewed toolchain bump | OpenSSL, libcurl and glibc are linked dynamically, so image rebuilds pick up their fixes |

## 5. Build environment

Every package is pinned to an exact version in `mongod-8.0.yaml`. Bumps are reviewed changes to
that list.

| Package | Version | Why |
| --- | --- | --- |
| `gcc-11` | 11.5.0-r12 | C and C++ compiler |
| `binutils` | 2.47-r4 | `ar`, `as`, `nm`, `objcopy`, `objdump`, `strip`, `dwp` |
| `lld-23` | 23.1.6-r1 | linker |
| `libatomic` | 16.2.0-r5 | `-latomic`, see patch 0001 |
| `glibc-2.44-dev` | 2.44-r31 | C library headers |
| `openssl-4.0-dev` | 4.0.3-r8 | TLS |
| `curl-dev` | 8.23.0-r4 | HTTP client, links `libcurl.so.4` |
| `xz-dev` | 5.8.4-r2 | lzma |
| `python-3.12` | 3.12.16_git20261116-r0 | Bazel repository rules and code generators |
| `gnutar` | 1.35-r16 | Bazel's npm rules pass GNU only flags such as `--delay-directory-restore`, which busybox tar rejects |
| `bash`, `busybox`, `coreutils`, `findutils`, `gawk`, `grep`, `sed`, `diffutils`, `patch`, `file`, `gzip`, `xz`, `unzip`, `zip`, `git`, `ca-certificates-bundle` | see the recipe | used by Bazel rules and MongoDB's scripts |

The packages above pull in their own dependencies, 132 packages in all for x86_64.

## 6. Patches

Patches apply with `patch -p1` to the extracted source tree, in order.

### 6.1 `0001-wolfi-system-gcc-toolchain.patch` (Bazel files only)

Makes Bazel use Wolfi's compiler instead of downloading MongoDB's toolchain.

- `bazel/utils.bzl`: maps `/etc/os-release` value `Wolfi *` to distro key `wolfi`.
- `bazel/platforms/local_config_platform.bzl`: gives the `wolfi` host platform the
  `use_mongo_toolchain` constraint, so the toolchain below is selected.
- `bazel/toolchains/cc/mongo_linux/mongo_toolchain.bzl`: for `wolfi`, creates the toolchain
  repository locally instead of downloading it.
  - Small wrapper scripts under `v4/bin/` run `gcc-11`, `g++-11`, `cpp-11` and `gcov-11`, plus
    binutils `ar`, `nm`, `ld`, `as`, `dwp`, `objdump` and `strip`, and binutils `objcopy` as
    `llvm-objcopy`. They are scripts, not symlinks, because GCC locates `cc1plus` from the path it
    was invoked by. Clang tools are stubs that exit 1.
  - It asks the compiler for its include search path (`g++-11 -xc++ -E -v /dev/null`) and
    declares those directories as builtin include directories.
  - Wolfi's `gcc-11` package has no `libatomic.so` link, so the repository gets a `lib/libatomic.so`
    symlink to `/usr/lib/libatomic.so.1` and adds that directory to the link search path.
- `mongo_toolchain.BUILD.tmpl` and `mongo_toolchain_flags_v4.bzl`: add a `SYSTEM_BUILTIN_DIRS`
  list, empty for the normal toolchain.
- `mongo_linux_cc_toolchain_config.bzl`: drops `-nostdinc++` for `wolfi`. The MongoDB toolchain
  passes it and lists the C++ headers explicitly. With Wolfi's compiler that is unnecessary, and
  adding the C++ header directory to C compiles breaks them, because libstdc++ ships its own
  `stdatomic.h`.
- `mongo_gdb.bzl`: for `wolfi`, defines the `@gdb//:gdb` target as a script that runs `gdb` from
  `PATH`.

### 6.2 `0002-community-build-without-enterprise.patch`

`src/BUILD.bazel` lists headers from `//src/mongo/db/modules/enterprise/...` in
`core_headers_library` without a condition. Without the private enterprise module, analysis fails
with `no such package 'src/mongo/db/modules/enterprise/src/audit'`. The patch removes those labels.

### 6.3 `0003-openssl-4.0.patch`

Updates the two files that do not compile against OpenSSL 4.0. Every change uses functions
available since OpenSSL 1.1, so the patched source still builds against OpenSSL 3.

- `src/mongo/util/net/openssl_init.cpp`: `ERR_remove_state` was removed in 4.0. OpenSSL 1.1 and
  later free per-thread error state on their own, so the call now only happens for OpenSSL older
  than 1.1.
- `src/mongo/util/net/ssl_manager_openssl.cpp`:
  - `ASN1_STRING` is opaque in 4.0. Direct `->data`, `->length` and `->type` access becomes
    `ASN1_STRING_get0_data`, `ASN1_STRING_length` and `ASN1_STRING_type`, and the removed
    `ASN1_STRING_data` becomes `ASN1_STRING_get0_data`.
  - `X509_get_subject_name`, `X509_get_issuer_name`, `X509_EXTENSION_get_object` and
    `X509_EXTENSION_get_data` return `const` pointers in 4.0, so the receiving variables and
    `convertX509ToSSLX509Name` take `const` pointers.

### 6.4 Patches the first trial needed, and gcc-11 does not

A first trial built with Wolfi's default GCC 16 and OpenSSL 3.6. It needed three more changes:
`#include <sys/syscall.h>` in two files, a `std::tuple` to `std::pair` change in the timeseries
bucket catalog, and `-include cstdint` for vendored abseil. With `gcc-11` none of them are needed.
The GCC 16 build also printed 219 warnings. The `gcc-11` build prints 1.

## 7. Bazel invocation

The recipe runs MongoDB's Bazel binary directly, with this `.bazelrc.wolfi`:

```
common --config=local
common --config=opt
common --//bazel/config:running_through_bazelisk
common --//bazel/config:release=True
common --define=MONGO_VERSION=8.0.38
common --build_enterprise=False
common --compiler_type=gcc
common --debug_symbols=False
common --fission=no
common --disable_warnings_as_errors=True
common --remote_cache=
common --remote_executor=
common --bes_backend=
common --repository_cache=$HOME/bazel-repo-cache
```

and two Bazel commands:

```sh
bazel --output_user_root="$HOME/bazel-root" --bazelrc=.bazelrc.wolfi build --nobuild //src/mongo/db:mongod
bazel --output_user_root="$HOME/bazel-root" --bazelrc=.bazelrc.wolfi build --repository_disable_download \
  --jobs="$MONGO_JOBS" --local_resources=cpu="$MONGO_JOBS" //src/mongo/db:mongod
```

The first is an analysis-only build. It downloads every external dependency, including the ones
toolchain and platform resolution need, which `bazel fetch` on its own misses. Bazel checks each
download against the sha256 in `MODULE.bazel.lock` or the WORKSPACE rule. The second compiles
with downloads disabled, so any dependency that is not already pinned and cached fails the build.

| Flag | Why |
| --- | --- |
| `--config=local` | no MongoDB remote services |
| `--config=opt` | optimized build, gcc, lld |
| `running_through_bazelisk` | the flag the wrapper normally sets, see section 2.2 |
| `release=True` | release code paths |
| `MONGO_VERSION` | the tag's own value can lag the tag |
| `--build_enterprise=False` | community build. `--config=opt` turns enterprise on, so this must come after it |
| `--compiler_type=gcc` | explicit, the default config picks clang |
| `--debug_symbols=False --fission=no` | no debug info, no split dwarf |
| `--disable_warnings_as_errors=True` | upstream treats warnings as errors only with its own toolchain |
| empty remote flags | explicit, even though the offline compile also blocks them |
| `--repository_cache` | one known place for every downloaded dependency |
| `--jobs`, `--local_resources` | memory is the limit, see section 9 |

`SOURCE_DATE_EPOCH` is set in the recipe to the commit date of the source tag (1794354117,
2026-11-10T23:41:57Z), and nothing is stamped.

## 8. Reproducibility and verification

What is in place:

1. Source: GitHub archive of the tag's commit hash, pinned by sha256.
2. Build environment: every package pinned by version.
3. Bazel: MongoDB's Bazel binary for the architecture, fetched by URL with a pinned sha256.
4. External Bazel dependencies: fetched in their own step, checked against MongoDB's lock hashes.
   The compile runs with downloads disabled.
5. Tool: melange runs from a pinned image digest (`build.sh`).
6. `SOURCE_DATE_EPOCH` fixed, no `--stamp`.

`build.sh` records three hashes in `packages/<arch>/SHA256SUMS`:

| Entry | What it is | Can a rebuild match it? |
| --- | --- | --- |
| `<apk>:data` | melange's `datahash` from `.PKGINFO`, the sha256 of the package's data section | yes |
| `<apk>:usr/bin/mongod` | sha256 of the binary | yes |
| `<apk>` | sha256 of the apk file | no, it includes the signature |

`.PKGINFO` also records the git commit of this repository, so a rebuild must use the same commit.

To check a published package:

```sh
git clone https://github.com/Jaturu/mongodb-wolfi && cd mongodb-wolfi
git checkout <release tag>
./build.sh --verify <published SHA256SUMS> x86_64
```

**Not yet done**: two independent builds have not been compared yet, so it is not yet shown that
the build is bit-for-bit reproducible. A build of the same source in a different directory and
without `SOURCE_DATE_EPOCH` produced a different `mongod` hash, which has not been investigated.
Also not yet done: the inputs archive on GHCR, build provenance attestations, and published
releases.

Vulnerability scanning: the package carries CPE `cpe:2.3:a:mongodb:mongodb:<version>`, and apko
copies it into the image SPDX SBOM. Grype matches `mongod` against NVD only when it scans that SBOM
(`grype sbom:<file>`). A plain image scan matches apk packages against Wolfi's security feed, which
has no entry for this package. Checked by setting the version to 8.0.3 in a copy of the SBOM:
Grype then reported CVE-2025-14847 for `mongod`.

## 9. Resources

Clean x86_64 build with `gcc-11`, 28 cores, 24 GB RAM, 8 GB swap, 2026-11-29:

| Measure | Value |
| --- | --- |
| Bazel actions | 5,029 |
| Wall clock, whole melange run | 55 min (3,296 s) at 12 jobs |
| Fetch step | about 2 min |
| Compile and link | 53.6 min |
| Bazel critical path | 84 s |
| Peak RAM | 21.4 GB anonymous memory plus 2 GB swap |
| At 20 jobs | out of memory, Bazel server killed (GCC 16 trial) |
| Disk | about 7.7 GB (4.3 GB workspace, 3.4 GB Bazel output root) |
| apk | 62.6 MB compressed, 222 MB installed |

Memory sets the job count, at about 1.7 GB per job. GitHub's standard hosted runners for public
repositories (4 cores, 16 GB) fit about 3 jobs.

`mongod` from this build reports OpenSSL 4.0.3, links `libatomic`, `libcurl`, `libssl.so.4`,
`libcrypto.so.4`, `libresolv`, `libstdc++`, `libm`, `libgcc_s` and `libc`, the same set as
Chainguard's `mongod`, and carries `GCC: (Wolfi 11.5.0-r12) 11.5.0` and `Linker: LLD 23.1.6` in
its `.comment` section.

## 10. Tests

- 119 of MongoDB's 168 unit test targets, built with the same toolchain and flags, passed. The
  rest had not run when the run was stopped. **Not yet done**: the remaining unit tests.
- **Not yet done**: resmoke `core`, the TLS suites (`ssl`, `ssl_x509`, `ssl_special`) and `ocsp`.
  These matter because of the OpenSSL 4.0 patch.
- The first trial package passed an application smoke test: Omada Software Controller 6.3.0.112
  against an empty database and against a restored 6.2.14 dump.

The test shell builds as `//src/mongo/shell:mongo`, and unit tests run with
`bazel test --test_tag_filters=mongo_unittest --build_tag_filters=mongo_unittest //src/mongo/...`.
resmoke's Python dependencies install with `poetry install --no-root --sync` from the source tree's
`poetry.lock`. Building `pymongo` from source there needs `CC=gcc-11`.

## 11. Problems hit and their causes

| Symptom | Cause | Fix |
| --- | --- | --- |
| `tar: unrecognized option '--delay-directory-restore'` | busybox tar | add `gnutar` |
| `Failed to query remote execution capabilities: PERMISSION_DENIED` | `.bazelrc` defaults to MongoDB's remote execution | `--config=local` |
| `No matching toolchains found for types @@bazel_tools//tools/cpp:toolchain_type` | Wolfi not in the toolchain distro map | patch 0001 |
| `no such target '@@gdb//:gdb'` | gdb download also keyed on distro | patch 0001 |
| `no such package 'src/mongo/db/modules/enterprise/src/audit'` | unconditional enterprise labels | patch 0002 |
| `clang++ failed` | default compiler type is clang | `--compiler_type=gcc` or `--config=opt` |
| `g++: fatal error: cannot execute 'cc1plus'` | GCC invoked through a symlink cannot find its own programs | wrapper scripts in patch 0001 |
| `unknown type name 'atomic_bool'` in libunwind | C++ include directory added to C compiles, picking libstdc++'s `stdatomic.h` | drop `-nostdinc++` and explicit C++ includes, patch 0001 |
| `This repository must be built through bazelisk` | Bazel run without the wrapper | `--//bazel/config:running_through_bazelisk` |
| `ERR_remove_state was not declared`, incomplete `ASN1_OCTET_STRING` | OpenSSL 4.0 | patch 0003 |
| `openssl-dev-3.6 ... trying to overwrite ... owned by openssl-4.0-dev` | `curl-dev` pulls in `openssl-4.0-dev` | build against OpenSSL 4.0 |
| `collect2: fatal error: cannot find 'ld'` | opt config passes `-fuse-ld=lld` | add `lld-23` |
| `ld.lld: error: unable to find library -latomic` | `gcc-11` package has no `libatomic.so` link | `libatomic` package plus the link in patch 0001 |
| `/home/build/bazel: Permission denied` | the source tree already has a `bazel/` directory, so the binary was copied into it | install the binary under `$HOME/.wolfi/` |
| `Failed to download repository @@platforms: download is disabled` | `bazel fetch` skips repositories that only toolchain resolution needs | fetch with `build --nobuild` |
| Bazel server killed, `Out of memory` in kernel log | too many parallel jobs | 12 jobs on 24 GB |

## 12. Not yet done

- aarch64 has not been built.
- Two builds have not been compared for reproducibility.
- The remaining unit tests and the resmoke suites have not run.
- CI does not publish anything yet. Signing, the apk repository, releases, attestations and the
  inputs archive come after the build is proven on hosted runners.
