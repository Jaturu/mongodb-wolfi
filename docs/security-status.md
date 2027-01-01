# Security status

Grype scanned the newest release of each package on 2027-01-01, x86_64. rescan.yml rewrites this page daily.

## mongod-8.0

Version 8.0.40-r0.

### MongoDB itself

Matched by MongoDB's version. This does not look at the libraries compiled into `mongod`.

None found.

Not affected according to `vex/`, not counted: CVE-2017-2665, CVE-2014-8180.

### Bundled libraries

Matched by the library versions MongoDB lists with its source. A match marked Not reviewed is only possible. MongoDB may have patched a library without changing its version. `mongod` may not use the affected code.

| Library | Critical | High | Medium | Low |
|---|---|---|---|---|
| MongoDB C Driver 1.27.6 | 0 | 0 | 11 | 3 |
| PCRE2 10.40 | 0 | 0 | 3 | 0 |
| libmongocrypt 1.8.4 | 0 | 0 | 2 | 1 |
| ICU4C 57.1 | 0 | 0 | 2 | 0 |
| Boost C++ Libraries 1.79.0 | 0 | 0 | 1 | 0 |
| **Total** | 0 | 0 | 19 | 4 |

| Library | CVE | Severity | Fixed in | Review |
|---|---|---|---|---|
| MongoDB C Driver 1.27.6 | CVE-2026-106428 | Medium | 1.30.13, 2.4.0 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2026-106431 | Medium | 1.30.13, 2.5.6 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2026-114645 | Medium | 1.30.14, 2.5.7 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2026-120684 | Medium | 1.30.15, 2.5.8 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2026-120955 | Medium | 1.30.15, 2.5.8 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2026-129939 | Medium | 1.30.16, 2.5.9 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2026-81524 | Medium | 2.5.1 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2026-84963 | Medium | 1.30.9, 2.5.2 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2026-84965 | Medium | 1.30.9, 2.5.2 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2026-88035 | Medium | 1.30.10, 2.5.3 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2026-88036 | Medium | 1.30.10, 2.5.2 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2025-12119 | Low | 1.30.6, 2.1.2 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2026-106438 | Low | 1.30.13, 2.5.6 | Not reviewed |
| MongoDB C Driver 1.27.6 | CVE-2026-4359 | Low | 1.30.8, 2.2.3 | Not reviewed |
| PCRE2 10.40 | CVE-2026-89156 | Medium | 10.48 | Not reviewed |
| PCRE2 10.40 | CVE-2026-89158 | Medium | 10.48 | Not reviewed |
| PCRE2 10.40 | CVE-2026-89160 | Medium | 10.48 | Not reviewed |
| libmongocrypt 1.8.4 | CVE-2026-106434 | Medium | 1.20.5 | Not reviewed |
| libmongocrypt 1.8.4 | CVE-2026-84962 | Medium | 1.20.2 | Not reviewed |
| libmongocrypt 1.8.4 | CVE-2026-81523 | Low | 1.20.3 | Not reviewed |
| ICU4C 57.1 | CVE-2017-15396 | Medium | 60.2 | Not reviewed |
| ICU4C 57.1 | CVE-2017-15422 | Medium | 60.1 | Not reviewed |
| Boost C++ Libraries 1.79.0 | CVE-2026-158277 | Medium | 2.11.2 | Not reviewed |

### Reviewed and not affected

These library matches do not apply to this MongoDB version and are not counted above. The review read the source and the x86_64 `mongod`. A new MongoDB version needs a new review.

| Library | CVE | Severity | Why it does not apply |
|---|---|---|---|
| ICU4C 57.1 | CVE-2016-6293 | Critical | MongoDB's copy of ICU 57.1 already has the fix. The affected function matches the ICU 58 version. |
| ICU4C 57.1 | CVE-2016-7415 | Critical | MongoDB's copy of ICU 57.1 already has the fix. The affected function matches the ICU 58 version. |
| ICU4C 57.1 | CVE-2017-14952 | Critical | MongoDB's copy of ICU 57.1 already has the fix. The second free is removed. The affected code is also not in the final `mongod` binary. |
| ICU4C 57.1 | CVE-2017-17484 | Critical | MongoDB's copy of ICU 57.1 already has the fix. The missing length check is there. The rest of the function differs from ICU 60, so this was checked by reading the code. |
| ICU4C 57.1 | CVE-2017-7867 | High | MongoDB's copy of ICU 57.1 already has the fix. The affected code matches the ICU 59 version. |
| ICU4C 57.1 | CVE-2017-7868 | High | MongoDB's copy of ICU 57.1 already has the fix. The affected code matches the ICU 59 version. |
| ICU4C 57.1 | CVE-2020-10531 | High | MongoDB's copy of ICU 57.1 already has the fix. The overflow check is there. |
| ICU4C 57.1 | CVE-2026-137326 | High | The unfixed code is compiled in. It runs only when a compound-text converter is copied, and no MongoDB code creates or copies one. |
| LibTomCrypt 1.18.2 | CVE-2019-17362 | Critical | The affected file is not in MongoDB's copy of LibTomCrypt. |
| MongoDB C Driver 1.27.6 | CVE-2026-106437 | High | `bson_reserve_buffer` is compiled in but nothing calls it. |
| MongoDB C Driver 1.27.6 | CVE-2026-120678 | High | The flaw is in the driver's network, TLS or GridFS code. MongoDB compiles only the BSON part of the driver. None of that code is in the source tree or in `mongod`. |
| MongoDB C Driver 1.27.6 | CVE-2026-120956 | High | The flaw is in the driver's network, TLS or GridFS code. MongoDB compiles only the BSON part of the driver. None of that code is in the source tree or in `mongod`. |
| MongoDB C Driver 1.27.6 | CVE-2026-6231 | High | `bson_validate` is compiled in. Only libmongocrypt's client-side encryption code calls it, and the server never reaches that code. |
| MongoDB C Driver 1.27.6 | CVE-2026-84964 | High | The flaw is in the driver's network, TLS or GridFS code. MongoDB compiles only the BSON part of the driver. None of that code is in the source tree or in `mongod`. |
| MongoDB C Driver 1.27.6 | CVE-2026-9100 | High | The flaw is in the driver's network, TLS or GridFS code. MongoDB compiles only the BSON part of the driver. None of that code is in the source tree or in `mongod`. |
| MongoDB C Driver 1.27.6 | CVE-2026-93393 | Critical | The flaw is in the driver's network, TLS or GridFS code. MongoDB compiles only the BSON part of the driver. None of that code is in the source tree or in `mongod`. |
| MongoDB C Driver 1.27.6 | CVE-2026-96746 | High | The flaw is in the driver's network, TLS or GridFS code. MongoDB compiles only the BSON part of the driver. None of that code is in the source tree or in `mongod`. |
| PCRE2 10.40 | CVE-2022-41409 | High | The flaw is in the `pcre2test` tool, which is not built. |
| PCRE2 10.40 | CVE-2026-89157 | High | The flaw only affects 32-bit systems. The packages are 64-bit, and nothing calls the function. |
| PCRE2 10.40 | CVE-2026-89161 | High | The flaw is in the PCRE2 fast-match function. MongoDB builds PCRE2 without JIT and nothing calls that function. |
| libmongocrypt 1.8.4 | CVE-2026-106429 | High | The affected code belongs to client-side encryption. Only two MongoDB functions lead to it and nothing in the server calls them. Their only callers in the source are the `mongo` shell and tests. |
| libmongocrypt 1.8.4 | CVE-2026-106433 | High | The affected code belongs to client-side encryption. Only two MongoDB functions lead to it and nothing in the server calls them. Their only callers in the source are the `mongo` shell and tests. |
| libmongocrypt 1.8.4 | CVE-2026-84971 | High | The affected code belongs to client-side encryption. Only two MongoDB functions lead to it and nothing in the server calls them. Their only callers in the source are the `mongo` shell and tests. |
| zlib 1.3.2 | CVE-2026-85091 | High | The flaw is in zlib's gzip file functions. 8.0 does not compile them. 9.0 compiles them but they are not in the final `mongod` binary. |

## mongod-9.0

Version 9.0.9-r0.

### MongoDB itself

Matched by MongoDB's version. This does not look at the libraries compiled into `mongod`.

None found.

Not affected according to `vex/`, not counted: CVE-2017-2665, CVE-2014-8180.

### Bundled libraries

Matched by the library versions MongoDB lists with its source. A match marked Not reviewed is only possible. MongoDB may have patched a library without changing its version. `mongod` may not use the affected code.

| Library | Critical | High | Medium | Low |
|---|---|---|---|---|
| c-ares 1.27.0 | 0 | 1 | 1 | 0 |
| MongoDB C Driver 2.3.0 | 0 | 0 | 13 | 2 |
| PCRE2 10.40 | 0 | 0 | 3 | 0 |
| libmongocrypt 1.20.0 | 0 | 0 | 2 | 1 |
| ICU4C 57.1 | 0 | 0 | 2 | 0 |
| Boost C++ Libraries 1.88.0 | 0 | 0 | 1 | 0 |
| gRPC (C++) 1.74.1 | 0 | 0 | 1 | 0 |
| **Total** | 0 | 1 | 23 | 3 |

| Library | CVE | Severity | Fixed in | Review |
|---|---|---|---|---|
| c-ares 1.27.0 | CVE-2026-69184 | High | 1.34.7 | Affected. The unfixed code is compiled in. `mongod` uses it for DNS lookups only when `useGrpcForSearch` is on, and that is off by default. A malicious DNS server can then stall those lookups. |
| c-ares 1.27.0 | CVE-2026-69186 | Medium | 1.34.7 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-106428 | Medium | 1.30.13, 2.4.0 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-106431 | Medium | 1.30.13, 2.5.6 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-114645 | Medium | 1.30.14, 2.5.7 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-120684 | Medium | 1.30.15, 2.5.8 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-120955 | Medium | 1.30.15, 2.5.8 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-129939 | Medium | 1.30.16, 2.5.9 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-81524 | Medium | 2.5.1 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-84963 | Medium | 1.30.9, 2.5.2 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-84965 | Medium | 1.30.9, 2.5.2 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-88035 | Medium | 1.30.10, 2.5.3 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-88036 | Medium | 1.30.10, 2.5.2 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-93394 | Medium | 2.3.2 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-93395 | Medium | 2.3.1 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-106438 | Low | 1.30.13, 2.5.6 | Not reviewed |
| MongoDB C Driver 2.3.0 | CVE-2026-84969 | Low | 1.30.9, 2.5.2 | Not reviewed |
| PCRE2 10.40 | CVE-2026-89156 | Medium | 10.48 | Not reviewed |
| PCRE2 10.40 | CVE-2026-89158 | Medium | 10.48 | Not reviewed |
| PCRE2 10.40 | CVE-2026-89160 | Medium | 10.48 | Not reviewed |
| libmongocrypt 1.20.0 | CVE-2026-106434 | Medium | 1.20.5 | Not reviewed |
| libmongocrypt 1.20.0 | CVE-2026-84962 | Medium | 1.20.2 | Not reviewed |
| libmongocrypt 1.20.0 | CVE-2026-81523 | Low | 1.20.3 | Not reviewed |
| ICU4C 57.1 | CVE-2017-15396 | Medium | 60.2 | Not reviewed |
| ICU4C 57.1 | CVE-2017-15422 | Medium | 60.1 | Not reviewed |
| Boost C++ Libraries 1.88.0 | CVE-2026-158277 | Medium | 2.11.2 | Not reviewed |
| gRPC (C++) 1.74.1 | CVE-2026-84303 | Medium | 1.83.1 | Not reviewed |

### Reviewed and not affected

These library matches do not apply to this MongoDB version and are not counted above. The review read the source and the x86_64 `mongod`. A new MongoDB version needs a new review.

| Library | CVE | Severity | Why it does not apply |
|---|---|---|---|
| ICU4C 57.1 | CVE-2016-6293 | Critical | MongoDB's copy of ICU 57.1 already has the fix. The affected function matches the ICU 58 version. |
| ICU4C 57.1 | CVE-2016-7415 | Critical | MongoDB's copy of ICU 57.1 already has the fix. The affected function matches the ICU 58 version. |
| ICU4C 57.1 | CVE-2017-14952 | Critical | MongoDB's copy of ICU 57.1 already has the fix. The second free is removed. The affected code is also not in the final `mongod` binary. |
| ICU4C 57.1 | CVE-2017-17484 | Critical | MongoDB's copy of ICU 57.1 already has the fix. The missing length check is there. The rest of the function differs from ICU 60, so this was checked by reading the code. |
| ICU4C 57.1 | CVE-2017-7867 | High | MongoDB's copy of ICU 57.1 already has the fix. The affected code matches the ICU 59 version. |
| ICU4C 57.1 | CVE-2017-7868 | High | MongoDB's copy of ICU 57.1 already has the fix. The affected code matches the ICU 59 version. |
| ICU4C 57.1 | CVE-2020-10531 | High | MongoDB's copy of ICU 57.1 already has the fix. The overflow check is there. |
| ICU4C 57.1 | CVE-2026-137326 | High | The unfixed code is compiled in. It runs only when a compound-text converter is copied, and no MongoDB code creates or copies one. |
| LibTomCrypt 1.18.2 | CVE-2019-17362 | Critical | The affected file is not in MongoDB's copy of LibTomCrypt. |
| MongoDB C Driver 2.3.0 | CVE-2026-106437 | High | `bson_reserve_buffer` is compiled in but nothing calls it. |
| MongoDB C Driver 2.3.0 | CVE-2026-120678 | High | The flaw is in the driver's network, TLS or GridFS code. MongoDB compiles only the BSON part of the driver. None of that code is in the source tree or in `mongod`. |
| MongoDB C Driver 2.3.0 | CVE-2026-120956 | High | The flaw is in the driver's network, TLS or GridFS code. MongoDB compiles only the BSON part of the driver. None of that code is in the source tree or in `mongod`. |
| MongoDB C Driver 2.3.0 | CVE-2026-84964 | High | The flaw is in the driver's network, TLS or GridFS code. MongoDB compiles only the BSON part of the driver. None of that code is in the source tree or in `mongod`. |
| MongoDB C Driver 2.3.0 | CVE-2026-93393 | Critical | The flaw is in the driver's network, TLS or GridFS code. MongoDB compiles only the BSON part of the driver. None of that code is in the source tree or in `mongod`. |
| MongoDB C Driver 2.3.0 | CVE-2026-96746 | High | The flaw is in the driver's network, TLS or GridFS code. MongoDB compiles only the BSON part of the driver. None of that code is in the source tree or in `mongod`. |
| PCRE2 10.40 | CVE-2022-41409 | High | The flaw is in the `pcre2test` tool, which is not built. |
| PCRE2 10.40 | CVE-2026-89157 | High | The flaw only affects 32-bit systems. The packages are 64-bit, and nothing calls the function. |
| PCRE2 10.40 | CVE-2026-89161 | High | The flaw is in the PCRE2 fast-match function. MongoDB builds PCRE2 without JIT and nothing calls that function. |
| gRPC (C++) 1.74.1 | CVE-2026-33186 | Critical | The flaw is in gRPC-Go. MongoDB compiles gRPC C++, which is a different code base. |
| gRPC (C++) 1.74.1 | CVE-2026-84304 | High | The flaw is in gRPC-Go. MongoDB compiles gRPC C++, which is a different code base. |
| gRPC (C++) 1.74.1 | CVE-2026-84445 | High | The flaw is in gRPC-Go. MongoDB compiles gRPC C++, which is a different code base. |
| libmongocrypt 1.20.0 | CVE-2026-106429 | High | The affected code belongs to client-side encryption. Only two MongoDB functions lead to it and nothing in the server calls them. Their only callers in the source are the `mongo` shell and tests. |
| libmongocrypt 1.20.0 | CVE-2026-106433 | High | The affected code belongs to client-side encryption. Only two MongoDB functions lead to it and nothing in the server calls them. Their only callers in the source are the `mongo` shell and tests. |
| libmongocrypt 1.20.0 | CVE-2026-84971 | High | The affected code belongs to client-side encryption. Only two MongoDB functions lead to it and nothing in the server calls them. Their only callers in the source are the `mongo` shell and tests. |
| zlib 1.3.2 | CVE-2026-85091 | High | The flaw is in zlib's gzip file functions. 8.0 does not compile them. 9.0 compiles them but they are not in the final `mongod` binary. |

## mongod-entrypoint

Version 0.1.0-r0.

None found.
