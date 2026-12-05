# Building mongod 9.0 for Wolfi

`mongod-9.0` is built the same way as 8.0, which `docs/BUILD.md` describes in full. This document
lists only what differs for the 9.0 line. The recipe is `mongod-9.0.yaml`, its patches are in
`mongod-9.0/`, and its test settings are in `tests/mongod-9.0/`.

## Reference: Chainguard's mongod-9.0

Chainguard's 9.0 package is the reference build. Its 9.0.8-r4 binary was compared with a local
build of this recipe:

| | Chainguard 9.0.8-r4 | This recipe |
| --- | --- | --- |
| Compiler | GCC 14.4.0 | Wolfi `gcc-14` 14.4.0 |
| Rust (bundled by MongoDB's Bazel setup) | nightly 2026-02-11 | the same |
| OpenSSL | 4.0, dynamically linked | the same |
| Allocator | tcmalloc (google) | the same |
| Version string | no git hash | the same |
| Symbols | symbol table kept, no debug info | the same |
| Linker | LLD 23.1.6 | Wolfi `lld-23`, 23.1.7 at the time of the comparison |
| libatomic | linked | not linked |

## Toolchain

8.0 needs a patch to make Bazel use Wolfi's compiler. 9.0's Bazel setup has a `native_toolchain`
config that uses the compiler found on the host, so the recipe sets it with no patch:

```
common --config=native_toolchain
common --repo_env=CC=/usr/bin/gcc-14
common --repo_env=CXX=/usr/bin/g++-14
```

`gcc-14` is the version MongoDB's own 9.0 toolchain uses and the one Chainguard builds with.

## Generated files

MongoDB's `tools/bazel` wrapper writes some files before every build: a header list for each
source directory, a list of all headers, and `bazel/resmoke/.resmoke_suites_derived.bzl`. 9.0's
build fails without them. The wrapper never runs here, so the recipe's "Generate Bazel files" step
calls the same Python functions the wrapper calls. Wolfi's `fd` and `ripgrep` replace the binaries
the wrapper would download, and `py3.12-pyyaml` provides the YAML parser. `test.sh` runs the same
step from the recipe before it runs tests.

## Patches

| Patch | Purpose |
| --- | --- |
| `0001-openssl-4.0.patch` | 8.0's OpenSSL 4.0 patch to mongod's TLS code, regenerated against the 9.0 source |
| `0002-fixed-python-hash-seed.patch` | fixes Python's hash seed for MongoDB's code generators, as in 8.0. 9.0 adds two generator rules, which the patch also covers |
| `0003-grpc-openssl-4.0.patch` | the gRPC library bundled with 9.0 does not compile against OpenSSL 4.0, which returns `const` pointers from several certificate accessors. The patch adds `const` to those variables and reads an `ASN1_STRING` through its accessors |

8.0's enterprise module patch is not needed. The 9.0 community tree no longer references the
enterprise labels.

## Build size

A local build on x86_64 at 12 parallel jobs ran 12,588 Bazel actions in about 92 minutes, against
5,029 actions in about 55 minutes for 8.0. On GitHub's hosted runners a clean build can pass the
six hour job limit. Rerunning `build.yml` then resumes from the Bazel cache the stopped run saved.

## Tests

The tiers are the same as 8.0's, except that the `parallel` suite no longer exists in 9.0. The
latch tests 8.0 lists as known exceptions are gone from 9.0. The other two exceptions, the DHE
cipher suite test and the malformed OCSP staple test, still apply.

resmoke runs on the Python 3.13 that 9.0's Bazel setup downloads, where 8.0 used 3.11.
