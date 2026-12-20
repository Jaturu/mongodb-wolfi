# Security status

Grype scanned the newest release of each package on 2026-12-20, x86_64. rescan.yml rewrites this page daily.

## mongod-8.0

Version 8.0.40-r0.

### MongoDB itself

Matched by MongoDB's version. This does not look at the libraries compiled into `mongod`.

None found.

Not affected according to `vex/`, not counted: CVE-2017-2665, CVE-2014-8180.

### Bundled libraries

Matched by the library versions MongoDB lists with its source. These are possible matches and nobody has reviewed them. MongoDB may have patched a library without changing its version. `mongod` may not use the affected code.

| Library | Critical | High | Medium | Low |
|---|---|---|---|---|
| ICU4C 57.1 | 4 | 4 | 2 | 0 |
| MongoDB C Driver 1.27.6 | 1 | 7 | 11 | 3 |
| LibTomCrypt 1.18.2 | 1 | 0 | 0 | 0 |
| PCRE2 10.40 | 0 | 3 | 3 | 0 |
| libmongocrypt 1.8.4 | 0 | 3 | 2 | 1 |
| zlib 1.3.2 | 0 | 1 | 0 | 0 |
| **Total** | 6 | 18 | 18 | 4 |

| Library | CVE | Severity | Fixed in |
|---|---|---|---|
| ICU4C 57.1 | CVE-2016-6293 | Critical | No fix listed |
| ICU4C 57.1 | CVE-2016-7415 | Critical | No fix listed |
| ICU4C 57.1 | CVE-2017-14952 | Critical | No fix listed |
| ICU4C 57.1 | CVE-2017-17484 | Critical | No fix listed |
| ICU4C 57.1 | CVE-2017-7867 | High | No fix listed |
| ICU4C 57.1 | CVE-2017-7868 | High | No fix listed |
| ICU4C 57.1 | CVE-2020-10531 | High | No fix listed |
| ICU4C 57.1 | CVE-2026-137326 | High | No fix listed |
| ICU4C 57.1 | CVE-2017-15396 | Medium | 60.2 |
| ICU4C 57.1 | CVE-2017-15422 | Medium | 60.1 |
| MongoDB C Driver 1.27.6 | CVE-2026-93393 | Critical | 1.30.11, 2.5.4 |
| MongoDB C Driver 1.27.6 | CVE-2026-106437 | High | 1.30.13, 2.5.6 |
| MongoDB C Driver 1.27.6 | CVE-2026-120678 | High | 1.30.15, 2.5.8 |
| MongoDB C Driver 1.27.6 | CVE-2026-120956 | High | 1.30.15, 2.5.8 |
| MongoDB C Driver 1.27.6 | CVE-2026-6231 | High | 1.30.5, 2.0.2 |
| MongoDB C Driver 1.27.6 | CVE-2026-84964 | High | 1.30.9, 2.5.2 |
| MongoDB C Driver 1.27.6 | CVE-2026-9100 | High | 1.30.8, 2.2.4 |
| MongoDB C Driver 1.27.6 | CVE-2026-96746 | High | 1.30.12, 2.5.5 |
| MongoDB C Driver 1.27.6 | CVE-2026-106428 | Medium | 1.30.13, 2.4.0 |
| MongoDB C Driver 1.27.6 | CVE-2026-106431 | Medium | 1.30.13, 2.5.6 |
| MongoDB C Driver 1.27.6 | CVE-2026-114645 | Medium | 1.30.14, 2.5.7 |
| MongoDB C Driver 1.27.6 | CVE-2026-120684 | Medium | 1.30.15, 2.5.8 |
| MongoDB C Driver 1.27.6 | CVE-2026-120955 | Medium | 1.30.15, 2.5.8 |
| MongoDB C Driver 1.27.6 | CVE-2026-129939 | Medium | 1.30.16, 2.5.9 |
| MongoDB C Driver 1.27.6 | CVE-2026-81524 | Medium | 2.5.1 |
| MongoDB C Driver 1.27.6 | CVE-2026-84963 | Medium | 1.30.9, 2.5.2 |
| MongoDB C Driver 1.27.6 | CVE-2026-84965 | Medium | 1.30.9, 2.5.2 |
| MongoDB C Driver 1.27.6 | CVE-2026-88035 | Medium | 1.30.10, 2.5.3 |
| MongoDB C Driver 1.27.6 | CVE-2026-88036 | Medium | 1.30.10, 2.5.2 |
| MongoDB C Driver 1.27.6 | CVE-2025-12119 | Low | 1.30.6, 2.1.2 |
| MongoDB C Driver 1.27.6 | CVE-2026-106438 | Low | 1.30.13, 2.5.6 |
| MongoDB C Driver 1.27.6 | CVE-2026-4359 | Low | 1.30.8, 2.2.3 |
| LibTomCrypt 1.18.2 | CVE-2019-17362 | Critical | No fix listed |
| PCRE2 10.40 | CVE-2022-41409 | High | 10.41 |
| PCRE2 10.40 | CVE-2026-89157 | High | 10.48 |
| PCRE2 10.40 | CVE-2026-89161 | High | 10.48 |
| PCRE2 10.40 | CVE-2026-89156 | Medium | 10.48 |
| PCRE2 10.40 | CVE-2026-89158 | Medium | 10.48 |
| PCRE2 10.40 | CVE-2026-89160 | Medium | 10.48 |
| libmongocrypt 1.8.4 | CVE-2026-106429 | High | 1.20.5 |
| libmongocrypt 1.8.4 | CVE-2026-106433 | High | 1.20.5 |
| libmongocrypt 1.8.4 | CVE-2026-84971 | High | 1.20.4 |
| libmongocrypt 1.8.4 | CVE-2026-106434 | Medium | 1.20.5 |
| libmongocrypt 1.8.4 | CVE-2026-84962 | Medium | 1.20.2 |
| libmongocrypt 1.8.4 | CVE-2026-81523 | Low | 1.20.3 |
| zlib 1.3.2 | CVE-2026-85091 | High | 1.4 |

## mongod-9.0

Version 9.0.9-r0.

### MongoDB itself

Matched by MongoDB's version. This does not look at the libraries compiled into `mongod`.

None found.

Not affected according to `vex/`, not counted: CVE-2017-2665, CVE-2014-8180.

### Bundled libraries

Matched by the library versions MongoDB lists with its source. These are possible matches and nobody has reviewed them. MongoDB may have patched a library without changing its version. `mongod` may not use the affected code.

| Library | Critical | High | Medium | Low |
|---|---|---|---|---|
| ICU4C 57.1 | 4 | 4 | 2 | 0 |
| MongoDB C Driver 2.3.0 | 1 | 5 | 13 | 2 |
| gRPC (C++) 1.74.1 | 1 | 2 | 1 | 0 |
| LibTomCrypt 1.18.2 | 1 | 0 | 0 | 0 |
| PCRE2 10.40 | 0 | 3 | 3 | 0 |
| libmongocrypt 1.20.0 | 0 | 3 | 2 | 1 |
| c-ares 1.27.0 | 0 | 1 | 1 | 0 |
| zlib 1.3.2 | 0 | 1 | 0 | 0 |
| **Total** | 7 | 19 | 22 | 3 |

| Library | CVE | Severity | Fixed in |
|---|---|---|---|
| ICU4C 57.1 | CVE-2016-6293 | Critical | No fix listed |
| ICU4C 57.1 | CVE-2016-7415 | Critical | No fix listed |
| ICU4C 57.1 | CVE-2017-14952 | Critical | No fix listed |
| ICU4C 57.1 | CVE-2017-17484 | Critical | No fix listed |
| ICU4C 57.1 | CVE-2017-7867 | High | No fix listed |
| ICU4C 57.1 | CVE-2017-7868 | High | No fix listed |
| ICU4C 57.1 | CVE-2020-10531 | High | No fix listed |
| ICU4C 57.1 | CVE-2026-137326 | High | No fix listed |
| ICU4C 57.1 | CVE-2017-15396 | Medium | 60.2 |
| ICU4C 57.1 | CVE-2017-15422 | Medium | 60.1 |
| MongoDB C Driver 2.3.0 | CVE-2026-93393 | Critical | 1.30.11, 2.5.4 |
| MongoDB C Driver 2.3.0 | CVE-2026-106437 | High | 1.30.13, 2.5.6 |
| MongoDB C Driver 2.3.0 | CVE-2026-120678 | High | 1.30.15, 2.5.8 |
| MongoDB C Driver 2.3.0 | CVE-2026-120956 | High | 1.30.15, 2.5.8 |
| MongoDB C Driver 2.3.0 | CVE-2026-84964 | High | 1.30.9, 2.5.2 |
| MongoDB C Driver 2.3.0 | CVE-2026-96746 | High | 1.30.12, 2.5.5 |
| MongoDB C Driver 2.3.0 | CVE-2026-106428 | Medium | 1.30.13, 2.4.0 |
| MongoDB C Driver 2.3.0 | CVE-2026-106431 | Medium | 1.30.13, 2.5.6 |
| MongoDB C Driver 2.3.0 | CVE-2026-114645 | Medium | 1.30.14, 2.5.7 |
| MongoDB C Driver 2.3.0 | CVE-2026-120684 | Medium | 1.30.15, 2.5.8 |
| MongoDB C Driver 2.3.0 | CVE-2026-120955 | Medium | 1.30.15, 2.5.8 |
| MongoDB C Driver 2.3.0 | CVE-2026-129939 | Medium | 1.30.16, 2.5.9 |
| MongoDB C Driver 2.3.0 | CVE-2026-81524 | Medium | 2.5.1 |
| MongoDB C Driver 2.3.0 | CVE-2026-84963 | Medium | 1.30.9, 2.5.2 |
| MongoDB C Driver 2.3.0 | CVE-2026-84965 | Medium | 1.30.9, 2.5.2 |
| MongoDB C Driver 2.3.0 | CVE-2026-88035 | Medium | 1.30.10, 2.5.3 |
| MongoDB C Driver 2.3.0 | CVE-2026-88036 | Medium | 1.30.10, 2.5.2 |
| MongoDB C Driver 2.3.0 | CVE-2026-93394 | Medium | 2.3.2 |
| MongoDB C Driver 2.3.0 | CVE-2026-93395 | Medium | 2.3.1 |
| MongoDB C Driver 2.3.0 | CVE-2026-106438 | Low | 1.30.13, 2.5.6 |
| MongoDB C Driver 2.3.0 | CVE-2026-84969 | Low | 1.30.9, 2.5.2 |
| gRPC (C++) 1.74.1 | CVE-2026-33186 | Critical | 1.79.3 |
| gRPC (C++) 1.74.1 | CVE-2026-84304 | High | 1.83.1 |
| gRPC (C++) 1.74.1 | CVE-2026-84445 | High | 1.82.2, 1.83.2 |
| gRPC (C++) 1.74.1 | CVE-2026-84303 | Medium | 1.83.1 |
| LibTomCrypt 1.18.2 | CVE-2019-17362 | Critical | No fix listed |
| PCRE2 10.40 | CVE-2022-41409 | High | 10.41 |
| PCRE2 10.40 | CVE-2026-89157 | High | 10.48 |
| PCRE2 10.40 | CVE-2026-89161 | High | 10.48 |
| PCRE2 10.40 | CVE-2026-89156 | Medium | 10.48 |
| PCRE2 10.40 | CVE-2026-89158 | Medium | 10.48 |
| PCRE2 10.40 | CVE-2026-89160 | Medium | 10.48 |
| libmongocrypt 1.20.0 | CVE-2026-106429 | High | 1.20.5 |
| libmongocrypt 1.20.0 | CVE-2026-106433 | High | 1.20.5 |
| libmongocrypt 1.20.0 | CVE-2026-84971 | High | 1.20.4 |
| libmongocrypt 1.20.0 | CVE-2026-106434 | Medium | 1.20.5 |
| libmongocrypt 1.20.0 | CVE-2026-84962 | Medium | 1.20.2 |
| libmongocrypt 1.20.0 | CVE-2026-81523 | Low | 1.20.3 |
| c-ares 1.27.0 | CVE-2026-69184 | High | 1.34.7 |
| c-ares 1.27.0 | CVE-2026-69186 | Medium | 1.34.7 |
| zlib 1.3.2 | CVE-2026-85091 | High | 1.4 |

## mongod-entrypoint

Version 0.1.0-r0.

None found.
