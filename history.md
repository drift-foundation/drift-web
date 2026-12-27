# History

## 2026-08-11

- Shipped `web-rest@0.7.0` — validated response headers, server-owned connection close, and error-carried headers. Breaking release; see the break notes at the end of this entry.
- Root-caused and fixed a response-framing defect (`CORE_BUG`): an application calling `with_response_header(resp, "Connection", "close")` produced **two contradicting `Connection` fields** on the wire, and the server kept serving the socket it had just advertised closing, because the close decision was derived from the request alone.
  - New `packages/web-rest/src/headers.drift` holds one validation policy for every application-supplied header: RFC 9110 tchar names; values rejecting NUL/CR/LF/other C0/DEL while allowing SP, HTAB and UTF-8 above ASCII; nine case-insensitive server-owned/hop-by-hop reserved names. Precedence is first-match (invalid name → invalid value → reserved name), and the rejected value is never copied into the error.
  - `Response.header_keys`, `header_values` and the new `close_connection` are **module-private**. Encapsulation, not discipline, is what closes the bypass: a foreign module can neither construct a `Response` nor mutate its headers (`E-PRIVATE-FIELD`), so the serializer only ever receives validated state. `web.rest.http` reads through borrowed accessors, so the hot path stays copy-free.
  - `with_response_header` returns `core.Result<Void, HeaderError>`; rejection is observable and nothing is appended.
  - New `close_response_connection(resp)` is the supported way to close. `_dispatch_to_bytes` folds it with the request's own framing into ONE decision carried by a new `DispatchOut` struct alongside the serialized bytes, so the emitted `Connection` header and the socket's lifetime cannot disagree.
  - `packages/web-client/tests/e2e/pool_framing_test.drift` moved onto the owned API; it had been passing on client leniency while the wire was malformed.
- Added error-carried response headers, so a `503` can deliver the `Retry-After` a client needs to honor a backoff:
  - `RestError` gains a required `headers_json: String` — the ordered `[[name, value], …]` encoding produced by `headers.drift`, `"[]"` when empty. It is a String because a `pub error` field must be a projectable scalar (`Array`, `Optional` and wrapper structs are rejected with `E_PUB_ERROR_FIELD_NOT_PROJECTABLE`) and takes no default, so every construction site supplies it explicitly.
  - `with_error_header` shares the one validation policy. It is **atomic** on failure — an invalid or reserved new pair leaves the prior encoding byte-for-byte unchanged — and **permissive** about malformed prior state, rebuilding from empty exactly as `add_field` already discards unparseable `fields_json`.
  - The decode boundary validates **semantics, not just JSON shape**. `RestError` is publicly constructible, so well-formed JSON can carry a pair with a reserved name or a CR/LF value; a shape-only check would let that be re-encoded faithfully and reintroduce response splitting through the error path.
  - `error_envelope` is strict: any structurally or semantically invalid carried state yields a safe `500` with the current `event_id` and zero application headers, built directly rather than by recursing through `error_envelope`.
  - Headers survive on **both** error routes — the returned `Result::Err(RestError)` and the thrown `RestError` crossing `_dispatch_throws`. Typed events (`RestBadRequest` etc.) convert headerless.
  - Added `EVENT_UNAVAILABLE = "unavailable"`, and `_reason_phrase` now spells `422 Unprocessable Content` and `503 Service Unavailable`. DriftQuery was already shipping `HTTP/1.1 422 Unknown` on a live wire; that is fixed rather than migrated onto the new envelope unchanged.
- Tests (new web-rest unit/e2e files run plain + ASAN + memcheck; the consumer fixture runs plain + memcheck, which is what the consumer lane provides):
  - `packages/web-rest/tests/unit/header_validation_test.drift` — the Result/HeaderError contract, pinning literal tag values rather than comparing a constant against itself
  - `packages/web-rest/tests/unit/error_headers_test.drift` — atomic rejection, permissive rebuild, strict envelope, and the exact safe-500 bytes
  - `packages/web-rest/tests/e2e/response_header_framing_test.drift` — exactly one truthful `Connection`, rejected framing fields, headerless byte parity, ordered duplicate `Set-Cookie`, and a bodyless 204
  - `packages/web-rest/tests/e2e/server_owned_close_test.drift` — advertised close is honored, with a keep-alive control
  - `packages/web-rest/tests/e2e/rest_error_headers_test.drift` — live 503 + `Retry-After`, returned/thrown header-block parity, the 422 phrase, headerless typed events
  - `tests/consumer/rest_error_headers_test.drift` — facade-only reachability, including `HeaderError` matchable by a consumer
- **Correction to the rule recorded on 2026-07-26** (`web-client must bump whenever web-jwt/web-rest sources change`). That rule is wrong and is superseded here; the 2026-07-26 entry stands as historical record rather than being rewritten.
  - `tools/run-consumer-tests.sh` builds consumer fixtures with `drift deploy` from the manifest and states outright that these tests do not compile package source into the test binary. The `--src-root` co-sourcing in `tools/emit_test_plan.py` belongs to the `test` gate's web-client test binaries, not to the published artifact.
  - `compute_artifact_source_content_id` hashes the manifest artifact's identity, version, declared `module_paths`, `package_deps`, native deps and assets. `drift/manifest.json` declares web-client with its own modules and a net-tls dependency — no web-rest path, no web-rest dep. So a web-rest-only source change does not alter web-client's source content id.
  - The `ea3aa80` episode that seemed to prove the rule is explained by the *version* changing, which is itself an SCI input. It proves a bump happened, not that one was required. web-client is accordingly **not** bumped by this release.
- 0.7.0 break notes:
  - `RestError` gains a required `headers_json` field — direct constructors break and must pass `"[]"`.
  - `with_response_header` returns `core.Result<Void, HeaderError>` instead of `Void`.
  - `Response` header arrays are private; direct construction and direct header mutation from outside `web.rest.response` no longer compile.
  - Reserved header names are now rejected observably instead of being appended.
  - `Content-Type` is reserved, which makes an existing latent limitation explicit rather than adding one.

## 2026-02-26

- Initialized project history tracking.
- Added JWT design and usage guidance:
  - `docs/jwt-webtoken-design.md`
  - `docs/effective-web-jwt.md`
- Added initial `web-jwt` package skeleton and unit test suite.
- Completed `work/initial/plan.md` for `web.jwt` MVP.
- Resolved initial review blockers:
  - Drift const-literal compatibility for public JWT tag constants.
  - Strict-first verify behavior for missing `typ` when `require_typ_jwt=true`.
  - Temporal-claim arithmetic hardening with bounded timestamp clamping and typed `Optional` inference fix.
- Validation:
  - `just jwt-check-par` passed (5/5 unit tests).
- Added REST UX-first artifacts:
  - `docs/effective-web-rest.md`
  - `work/rest/plan.md`
  - `work/rest/progress.md`
- Delivered REST acceptance-test skeleton and minimal story-driven `web-rest` surface:
  - `packages/web-rest/src/{lib,errors,response,context,request,jwt_guard}.drift`
  - REST unit tests: `health_test`, `jwt_guard_test`, `validation_test`, `repro_array_push_struct_field`
- Validation:
  - `just test` passed (JWT unit + JWT e2e + REST unit suite).

## 2026-03-01

- Completed `web.rest` MVP internal machinery:
  - typed REST events in `packages/web-rest/src/events.drift`
  - router + `{name}` path parameter support in `packages/web-rest/src/router.drift`
  - builder, middleware chain, and dispatch pipeline in `packages/web-rest/src/app.drift`
- Aligned callback contracts back to the pinned plan:
  - callbacks use `(&Request, &mut Context)`
  - internal dispatch keeps framework-owned request mutation before shared callback reborrow
- Added HTTP listener integration:
  - HTTP parsing/serialization in `packages/web-rest/src/http.drift`
  - TCP listener/serve loop in `packages/web-rest/src/server.drift`
  - shared cross-VT stop lifecycle via `Arc<AtomicBool>`
- Expanded REST test coverage:
  - `dispatch_test`
  - `http_test`
  - `server_test`
- Fixed HTTP-path issues discovered in review:
  - query string split/parsing before routing
  - incomplete/truncated request body rejection
  - integration tests now exercise the real `listen_app()` / `serve()` / `stop()` lifecycle
- Pinned and reported a compiler defect:
  - `CORE_BUG`: Arc-in-struct field borrow via `.get()` suppressed destructor emission and leaked the Arc backing allocation
  - Added repro: `packages/web-rest/tests/unit/repro_arc_struct_drop.drift`
  - Added bug note: `work/rest/CORE_BUG-arc-struct-field-drop-leak.md`
- Upstream compiler issues were fixed and the project validated cleanly afterward.
- Validation:
  - `just rest-check-par` passed
  - `just test` passed

## 2026-03-03

- Completed REST stress and correctness coverage:
  - added `packages/web-rest/tests/stress/stress_test.drift`
  - covered sequential mixed requests, concurrent clients, lifecycle cycling, large headers, malformed requests, slow clients, large responses, and keep-alive sustained load
- Added HTTP/1.1 keep-alive support to `web.rest`:
  - persistent per-connection request loop in `packages/web-rest/src/server.drift`
  - remainder-preserving buffered request reader in `packages/web-rest/src/http.drift`
  - `Connection: keep-alive` default response behavior with client `Connection: close` opt-out
  - idle keep-alive timeout and short-write-safe response flushing
- Added a VT-first public server lifecycle API:
  - `start()`
  - `server_port()`
  - `shutdown()`
  - low-level server primitives were demoted from the `web.rest` facade and retained under `web.rest.server`
- Expanded performance investigation and harnesses:
  - added perf baselines and decomposition tests under `packages/web-rest/tests/perf/`
  - corrected benchmark methodology to avoid main-thread I/O polling distortion by running client/server on virtual threads
  - established credible keep-alive baseline throughput for `web.rest`
- Added same-hardware comparison baselines against Go:
  - raw TCP control
  - minimal `net/http` keep-alive health path
- Re-ran Drift baselines with optimized toolchain/runtime support:
  - optimized raw TCP baseline improved materially over dev build
  - optimized `web.rest` keep-alive health benchmark outperformed Go `net/http` on the same machine/workload
  - framework overhead was pinned to a small per-request cost above the Drift raw TCP floor
- Added staged performance protection:
  - ratio-based `perf-smoke` guard against same-run Go baselines
  - guard uses optimized Drift baselines plus Go reference baselines on the same machine
  - shell orchestration passes Go baseline values into Drift via `std.env`
  - guard remains separate from default correctness suites
- Pinned and documented the performance false alarm root cause:
  - main-thread socket I/O in current Drift runtime polls at a 10ms quantum
  - reports added under `work/rest/` for VT loopback baseline, allocation bottleneck analysis, and main-thread poll behavior
- Validation:
  - `just test` passed
  - `just rest-stress` passed
  - `just rest-perf` passed

## 2026-03-10

- Completed `web.rest` UX Pass 2 request parsing and validation layer:
  - JSON field extraction helpers in `packages/web-rest/src/json_extract.drift`
  - source-agnostic validators in `packages/web-rest/src/validators.drift`
  - validation collector in `packages/web-rest/src/validation_collector.drift`
- Converted REST UX contract tests into real acceptance coverage:
  - stories 1-5 and 7 in `packages/web-rest/tests/unit/ux_pass2_test.drift`
  - focused helper coverage in `json_extract_test`, `validators_test`, and `validation_collector_test`
- Adopted additive shared JSON for request bodies:
  - `body_json(req)` now returns `std.json.JsonHandle`
  - `JsonHandle` is re-exported from `web.rest`
  - public callback contracts remain on `&Request`
- Landed request-body JSON caching on the normal dispatch path:
  - dispatch populates request-scoped cached JSON root handles
  - `body_json(req)` returns cached handles on framework-managed requests
  - direct/manual request usage remains correct but may reparse outside dispatch
  - `cache_body_json()` was removed from the public `web.rest` facade
- Closed the upstream JSON-sharing design loop:
  - reviewed and sent `work/rest-next/shared-json-proposal.md` as the additive shared-JSON direction
  - aligned `web.rest` with delivered `std.json.JsonHandle`
- Validation:
  - `just rest-check-par` passed
  - `just test` passed
  - `just stress-test` passed
  - `just perf-smoke` passed

## 2026-03-15

- Adopted standardized downstream packaging via `drift deploy`:
  - added `drift-package.json` with two published package artifacts:
    - `web-jwt@0.1.0`
    - `web-rest@0.1.0`
  - `web-rest` declares packaged dependency on `web-jwt@0.1.0`
  - added deploy entrypoint in `justfile`
- Aligned published package metadata with actual Drift module namespaces:
  - explicit `module_namespace` for `web.jwt`
  - explicit `module_namespace` for `web.rest`
- Added consumer-facing package docs:
  - `docs/integration.md`
  - refreshed `README.md` for signed package consumption
  - bundled deploy assets for published packages
- Validated real signed-package publish in a shared library root:
  - both packages build, sign, smoke, and publish in a single run
  - publish works alongside unrelated packages such as `net-tls`
  - no shared-root workarounds required after upstream compiler/deploy fixes through `0.27.62`
- Consumer model is now pinned and documented:
  - `driftc 0.27.59+` required initially; shared-root deploy validation completed on `0.27.62`
  - consumers use `--package-root <library-root>` plus exact `--dep web-jwt@0.1.0` / `--dep web-rest@0.1.0`

## 2026-03-17

- Advanced `web.client` to a session-first outbound HTTP/HTTPS client:
  - `Session` is now the primary public client abstraction
  - Arc-backed shared session state landed in `packages/web-client/src/session.drift`
  - one-shot request sending was retained only as secondary `send_once(...)` sugar
- Added first-pass session-backed cookie support to `web.client`:
  - `Set-Cookie` parsing and storage in `packages/web-client/src/cookie.drift`
  - host-only, domain, path, `Secure`, overwrite, and `Max-Age=0` handling
  - integrated request/response cookie flow through the session send path
- Tightened session concurrency shape after upstream stdlib fixes:
  - restored `&Session` public API once `Mutex.lock(&self)` became available in Drift `0.27.68`
  - reduced cookie locking scope so request I/O no longer holds a session-wide lock
- Added supporting REST response-header support for cookie e2e coverage:
  - `with_response_header(...)` on `web.rest.Response`
  - HTTP response serialization now emits custom response headers
- Expanded client validation:
  - session-first HTTP and HTTPS e2e coverage
  - integrated cookie e2e coverage for roundtrip, secure-on-HTTP rejection, path scoping, overwrite, deletion, and host/domain safety cases
- Downstream TLS/package floor advanced:
  - `net-tls@0.3.2` is the pinned external TLS dependency for `web-client`
  - recommended minimum downstream Drift toolchain is now `0.27.71` / runtime ABI `6`
  - `net-tls` consumption uses compressed signed package artifacts (`.zdmp` + `.sig`) under the standard package-root flow
- Bumped published `drift-web` package versions to `0.2.1`:
  - `web-jwt@0.2.1`
  - `web-rest@0.2.1`
  - `web-client@0.2.1`

## 2026-03-20

- Added session-backed connection pooling to `web.client`:
  - TCP and TLS pool state in `packages/web-client/src/pool.drift`
  - pooled send/remainder tracking in `packages/web-client/src/transport.drift`
  - session-level pooled request flow in `packages/web-client/src/session.drift`
- Hardened pooling correctness after review:
  - pooled retries are now limited to idempotent methods plus narrow stale-connection signals
  - caller-specified `Connection` headers are preserved without duplicate `Connection: keep-alive` injection
  - cookie/session state remains compatible with pooled request flow
- Expanded client validation:
  - HTTP pool reuse e2e coverage in `packages/web-client/tests/e2e/pool_reuse_test.drift`
  - HTTPS same-session repeated-request validation in `packages/web-client/tests/e2e/https_e2e_test.drift`
  - pooled client perf harness added in `packages/web-client/tests/perf/pool_perf_test.drift`
- Aligned downstream package-root handling with staged certification flows:
  - client `justfile` recipes now read package roots from environment instead of hardcoding `~/opt/drift/libs`
  - resolution order supports staged overrides before falling back to the local interactive default
- Advanced downstream TLS dependency/toolchain alignment:
  - `web-client` now consumes `net-tls@0.3.10`
  - repository/toolchain work tracks current compiler releases through the opaque-pointer and codegen hygiene fixes
- Bumped published `drift-web` package versions to `0.2.7`:
  - `web-jwt@0.2.7`
  - `web-rest@0.2.7`
  - `web-client@0.2.7`

## 2026-03-21

- Standardized `drift-web` around the new public certification surface:
  - `just test` is now the correctness gate and runs the full suite under:
    - plain
    - `DRIFT_ASAN=1`
    - `DRIFT_MEMCHECK=1`
  - `just perf` is now a machine-keyed pass/fail anomaly gate:
    - baselines live in `perf-baselines.json`
    - unknown hosts fail closed
    - baseline sampling is driven by `tools/perf_baseline_sample.sh`
  - `just stress` is now the repo-owned stability/state gate:
    - REST concurrency/state stress via `packages/web-rest/tests/stress/stress_test.drift`
    - TLS negative-path contamination stress via `packages/web-client/tests/stress/tls_contamination_test.drift`
    - stale pooled-connection recovery stress via `packages/web-client/tests/stress/pool_stale_test.drift`
- Hardened the client HTTPS harness and stress tooling:
  - replaced the old bind-close-rebind / fake-READY flow with server-owned `:0` binding and atomic JSON port publication
  - added dedicated client stress harness support in `tools/run-stress-client.sh`
  - added `/health-drop` / forced stale-socket coverage so pool stress now exercises real dead-socket recovery instead of only orderly close handling
- Advanced downstream client/toolchain alignment:
  - `web-client` now consumes `net-tls@0.3.11`
  - current downstream/runtime guidance tracks the `0.27.99` SIGPIPE runtime fix for network failure paths

- Bumped published `drift-web` package versions to `0.2.9`:
  - `web-jwt@0.2.9`
  - `web-rest@0.2.9`
  - `web-client@0.2.9`

- Tightened certification/release toolchain alignment:
  - public certification gates are being aligned to the strict `DRIFT_TOOLCHAIN_ROOT` contract
  - orchestrator-facing flows no longer treat ambient `PATH` as an acceptable source of `drift` / `driftc`
- Advanced downstream TLS dependency again:
  - `web-client` now consumes `net-tls@0.3.13`
- Bumped published `drift-web` package versions to `0.2.10`:
  - `web-jwt@0.2.10`
  - `web-rest@0.2.10`
  - `web-client@0.2.10`

- Strengthened the `web.rest` certification floor with new REST-owned e2e baselines:
  - `packages/web-rest/tests/e2e/startup_test.drift` now pins the minimal `rest.start()` -> `rest.shutdown()` lifecycle
  - `packages/web-rest/tests/e2e/serve_test.drift` now proves the smallest real boot + serve one request + shutdown path
  - both are wired into `just test` via `rest-e2e-par`, so toolchain regressions in the public `rest.start()` path fail certification earlier
- Bumped published `drift-web` package versions to `0.2.11`:
  - `web-jwt@0.2.11`
  - `web-rest@0.2.11`
  - `web-client@0.2.11`

- Added package-consumer regression coverage to the default test surface:
  - `tools/run-consumer-tests.sh` now compiles tiny downstream-style programs against published packages via `--package-root` + `--dep`
  - initial consumer-path coverage includes:
    - `web-jwt` minimal consumer compile
    - `web-rest` startup consumer compile
    - `web-rest` tiny serve consumer compile/run
    - `web-client` minimal consumer compile
  - this closes a missing coverage class where package consumption can fail even when in-repo source-built tests pass
- Bumped published `drift-web` package versions to `0.2.12`:
  - `web-jwt@0.2.12`
  - `web-rest@0.2.12`
  - `web-client@0.2.12`

- Fixed `web.rest` zero-timeout startup behavior:
  - separated the outer `rest.start()` / accept-loop timeout from per-connection I/O timeout in `packages/web-rest/src/server.drift`
  - per-connection reads now use `handle.idle_timeout_ms` instead of inheriting the startup timeout
  - explicit short read deadlines in stress coverage are now configured through `handle.idle_timeout_ms`
- Strengthened regression coverage for the `millis=0` path:
  - `packages/web-rest/tests/e2e/zero_timeout_test.drift` now covers 5 separate connections plus keep-alive and `Connection: close`
  - `tests/consumer/rest_sequential_test.drift` now exercises the same `millis=0` trigger through consumed packages
  - source-built and consumer-built coverage now both pin the exact sequential separate-connection failure class reported by the app team
- Bumped published `drift-web` package versions to `0.2.13`:
  - `web-jwt@0.2.13`
  - `web-rest@0.2.13`
  - `web-client@0.2.13`

## 2026-04-10

- Exposed throws-style route registration on the public `web.rest` facade:
  - `packages/web-rest/src/lib.drift` now exports:
    - `add_throws_route`
    - `add_group_throws_route`
  - this closes a public API gap where the framework already supported throws-style route handling internally but downstream apps could not access it through the published package surface
- Added public-surface regression coverage for throws-style routes:
  - source-built public-facade coverage in `packages/web-rest/tests/unit/throws_route_test.drift`
  - consumer-path package coverage in `tests/consumer/rest_throws_test.drift`
  - coverage now exercises:
    - top-level throws routes
    - group throws routes
    - framework exception mapping across the typed REST event classes
    - mixed nothrow + throws route coexistence
    - guarded group behavior through the public route API
- Expanded the default consumer-path suite:
  - `tools/run-consumer-tests.sh` now includes the throws-route consumer regression so `just test` would catch future “works internally but not from the published package facade” gaps earlier
  - `consumer-check` passes all 6 consumer tests under memcheck on the updated compiler, including `rest_throws_test` and the layered package-root `client_compile_test`
- Bumped published `drift-web` package versions to `0.2.15`:
  - `web-jwt@0.2.15`
  - `web-rest@0.2.15`
  - `web-client@0.2.15`

## 2026-04-15

- Adopted the new structured-diagnostics API across the REST error / throws path:
  - `RestError` now carries `fields: Array<core.DiagnosticEntry>` instead of parallel `field_keys` / `field_values: Array<String>` (`packages/web-rest/src/errors.drift`)
  - each typed REST exception in `packages/web-rest/src/events.drift` (`RestBadRequest`, `RestUnauthorized`, `RestForbidden`, `RestNotFound`, `RestConflict`, `RestInternal`) gains a `fields: DiagnosticValue` payload
  - added `implement core.Throw for RestError` so a `RestError` value re-throws as the matching typed exception per status, propagating its `fields` as `DiagnosticValue::Object`
  - `_dispatch_throws` (`packages/web-rest/src/app.drift`) now extracts `fields` from exception attrs and constructs `RestError` directly with the structured payload
  - `error_envelope` (`packages/web-rest/src/response.drift`) and `merge_validation_error` (`packages/web-rest/src/validation_collector.drift`) updated to iterate the new `Array<DiagnosticEntry>` shape
- Updated all affected REST unit tests to the new field-array shape (`dispatch_test`, `json_extract_test`, `throws_route_test`, `ux_pass2_test`, `validation_test`, `validation_collector_test`, `validators_test`)
- Added the K28 diagnostic probe package to exercise package-boundary `Throw`/`Result` interaction:
  - new `or-throw-probe` library at `packages/or-throw-probe/src/lib.drift` exposing `ProbeError` + `ProbeException` (with `core.Throw` impl) and `make_probe_ok` / `make_probe_err` / `make_string_err`
  - registered as a published artifact in `drift/manifest.json` (`or-throw-probe@0.0.1`) and trusted under `probe.*` in `drift/trust.json`
  - source-built unit coverage in `packages/web-rest/tests/unit/or_throw_probe_test.drift`
  - new consumer-path coverage:
    - `tests/consumer/or_throw_probe_test.drift` — package-local `ProbeError` + stdlib `String` over the package boundary
    - `tests/consumer/rest_or_throw_test.drift` — typed `Throw` regression through the REST package
  - `tools/run-consumer-tests.sh` runs the two new consumer tests
- Picked up promoted toolchain `driftc 0.27.198 / git f3aeff68` (Array<String> / Result::Ok ownership regression fixed plus expanded ownership-matrix + package-boundary coverage upstream)
- Validation under the new toolchain:
  - `just rest-check-par` — 16/16 REST unit tests pass
  - `just test` — full suite green, memcheck clean (0 leaks, 0 errors) including all consumer tests
  - `just stress-test` and `just perf-smoke` — pass

## 2026-05-12

- Migrated drift-web to staged toolchain `drift 0.31.67 / ABI 14` (full plan and review notes in `work/abi14-migration-report.md`):
  - all public Result error carriers are now `pub error` types; manual `core.Diagnostic` and `core.Throw` impls deleted (compiler synthesizes both):
    - `JwtError`, `JwtConfigError` in `packages/web-jwt/src/errors.drift`
    - `ClientError` in `packages/web-client/src/errors.drift`
    - `ProbeError` in `packages/or-throw-probe/src/lib.drift` (`ProbeException` retired — the carrier IS the throw type under ABI 14)
    - `RestError` in `packages/web-rest/src/errors.drift` — fields shape changed from `Array<core.DiagnosticEntry>` to canonical lex-ordered `fields_json: String` (built via `std.json` end-to-end; invariant: empty == `"{}"`, never `""`)
  - the six typed REST events in `packages/web-rest/src/events.drift` are now `pub error Rest{BadRequest,Unauthorized,Forbidden,NotFound,Conflict,Internal}` with `tag, message, fields_json` scalar fields (replacing the old `pub exception ...(fields: DiagnosticValue)` shape)
  - `_dispatch_throws` (`packages/web-rest/src/app.drift`) rewritten to typed catch projection: seven arms, `errors:RestError` first (for the `or_throw` pathway) then 6× `events:Rest*` (for explicit handler throws), both converging on the same `Result::Err(RestError)` shape; no more `e.attrs[...]` dynamic projection
  - `error_envelope` (`packages/web-rest/src/response.drift`) now passes `fields_json` through a defensive `_safe_fields_json` helper before splicing into the response body: since `RestError` is a `pub error` and callers can hand-construct one with arbitrary content, the helper parses `fields_json` and falls back to `"{}"` if it's not a JSON object — every error response stays well-formed regardless of caller misuse (covered by `validation_test::scenario_error_envelope_fields_json_{not_json,is_array}`)
  - new public helper `web.rest.field(err: &RestError, key: &String) nothrow -> Optional<String>` so consumers don't have to reach into `std.json` to read a single field
  - `merge_validation_error` (`packages/web-rest/src/validation_collector.drift`) now bridges `fields_json: String` → `ValidationErrors` via `json.parse` + `node.entries()` iterator
- Updated all affected unit and consumer tests to the new typed-catch / `fields_json` shape (`dispatch_test`, `middleware_test`, `throws_route_test`, `json_extract_test`, `validation_test`, `validators_test`, `validation_collector_test`, `ux_pass2_test`, `or_throw_probe_test`, plus consumer-side `rest_middleware_test`, `rest_throws_test`, `rest_throws_implicit_wrap_test`, `or_throw_probe_test`)
- Updated framework docs to match (`docs/effective-web-jwt.md`, `docs/effective-web-rest.md`)
- Pre-prepare manifest consistency check (`tools/check-manifest-consistency.sh`) updated to v2-manifest semantics: dep versions are `M`/`M.N` ranges that must prefix the declared concrete version, not exact-match
- Bumped published `drift-web` package versions:
  - `web-jwt@0.4.0`
  - `web-rest@0.5.0` (+ `web-jwt` dep range 0.3 → 0.4)
  - `web-client@0.4.0` (+ `net-tls` dep range 0.4 → 0.5; resolves to `net-tls@0.5.0`)
  - `or-throw-probe@0.0.2`
- Validation under the staged toolchain:
  - `just rest-check-par` — 18/18 REST unit tests pass
  - `just jwt-check-par` — 5/5 JWT unit tests pass
  - `just consumer-check` — 11/11 consumer tests pass
  - `just test` — full suite green (plain + ASAN + memcheck concurrent), memcheck clean (0 leaks, 0 errors)
  - `just stress-test` and `just perf-smoke` — pass

- Patch bump `web-rest@0.5.0` → `web-rest@0.5.1`: doc-only fix to `docs/effective-web-rest.md` after the app team reported the Request-Accessor block listed `req.body_json()` (method-style) returning `Result<JsonNode, RestError>`. Actual API is `rest.body_json(req)` (free function on the `rest` facade) returning `Result<JsonHandle, RestError>` — JsonHandle is Arc-backed (O(1) clone) and dispatch caches the parse. The other three accessors in the same block (`path_param`, `query_param`, `require_query_param`) were also corrected to free-function form for consistency. No source changes; per-immutability discipline a doc asset edit requires a new version number rather than a republished 0.5.0.
- Validation under certified toolchain `drift-0.31.67+abi14`:
  - `just rest-check-par` — 18/18 pass (sanity check; behavior unchanged)

## 2026-06-26

- Migrated to staged toolchain `drift-0.33.58+abi18` and staged `net-tls@0.6.0` (pool-wide re-cert for the v2 signed-claim clean break).
- Signed-schema clean break (driftc 0.33.57, certified in 0.33.58): author/cert claim bodies → **schema v2** (required `artifact_kind` ∈ {`package`,`app`}; cert adds a signed deploy-relative `artifact_path`), provenance → **schema v4** (required `source_content_id`). The SCI now hashes the artifact `kind`. v1 claims / v3 provenance are rejected outright. CLI: `drift verify-package` / `drift verify-app` are top-level; `drift trust verify-package` removed.
- Artifact-kind migration **reversed**: canonical kinds are now exactly `package` and `app`; `library` is a deprecated alias. `drift/manifest.json` updated `kind: "library"` → `kind: "package"` for all four artifacts.
- `net-tls@0.6.0` is API-compatible with `0.5.3` (web-client compiles + links clean) — itself a re-cert bump; no source changes required anywhere in drift-web. The slice-2 nested-struct-array `String` CORE_BUG fix is lowering-only and does not apply (no `arrayElem.struct.stringField + concat` shapes in any package).
- Bumped published `drift-web` package versions (minor — downstream compat affected by the re-cert / dep-range moves):
  - `web-jwt@0.4.2` → `web-jwt@0.5.0`
  - `web-rest@0.5.6` → `web-rest@0.6.0` (+ `web-jwt` dep range 0.4 → 0.5)
  - `web-client@0.4.2` → `web-client@0.5.0` (+ `net-tls` dep range 0.5 → 0.6; resolves to `net-tls@0.6.0`, SCI `16bce968…`)
  - `or-throw-probe@0.0.3` → `or-throw-probe@0.1.0`
- Re-minted all four `drift/*.author-claim` as v2 and re-resolved `drift/lock.json` via `just reseal`; `drift trust check` green on all four.
- Consumer-doc refresh (shipped assets — stale v0-trust-model language): `docs/integration-guide.md` and `README.md` updated — ABI floor `6` → `0.33.58+abi18`; `.sig` detached-signature sidecars → the trust-v1 `.author-claim` / `.cert-claim` / `.provenance.zst` set; bundled stdlib `std.zdmp` → `std.dmp`; added `drift verify-package` to the consume flow. (Doc-asset edits fold into this same first-time re-cut — versions not yet published.)
- Validation under the staged toolchain `drift-0.33.58+abi18`:
  - `just test` — full suite green (unit/e2e plain + ASAN + memcheck; `client-https-e2e` against `net-tls@0.6.0`; `consumer-check` against published `.zdmp`)
  - `just stress` — all scenarios pass (REST concurrency, TLS contamination, pool-stale; + memcheck pass over the client scenarios)
  - `just perf-smoke` — informational; `drift_rest_ratio` 1.26 missed its internal 1.40 gate, attributed to host measurement environment (powersave governor, quantized Go baselines reproduce identically across runs); metadata-only change cannot affect codegen.

## 2026-07-17

- Migrated to staged toolchain `drift-0.33.83+abi21` (match-arm ownership enforcement; per the 2026-07-17 drift-lang staging advisory and the net-tls team's migration report) with staged `net-tls@0.6.2`.
- Source migration was four one-line fixes, all the same shape — `return core.Result::Err(e)` from a match arm with a non-Copy `RestError` binder now requires spelling the transfer (`move e`), all in web-rest test files:
  - `packages/web-rest/tests/unit/dispatch_test.drift` (3 sites: `_echo_id_handler`, `_multi_param_handler` ×2)
  - `packages/web-rest/tests/stress/stress_test.drift` (1 site: `_echo_body_handler`)
  - Zero package-source changes: the `Result::Err(e)` re-wraps in `packages/*/src/` all compiled clean (compiler-driven migration only; no speculative `move`s added, per advisory guidance). All 68 test-plan builds, stress/perf builds, the inline https-e2e compile, and all 10 consumer test files type-check clean on 0.33.83.
- ABI floor 18 → 21 (documented floor was `0.33.58+abi18`; the build itself comes from abi19 — ABI 21 landed with 0.33.80's blocking-FFI facility, no runtime change from 0.33.83 itself) — full rebuild absorbed in this cycle.
- Bumped published versions (patch — content change under version immutability; ABI bump requires fresh version numbers regardless):
  - `web-jwt@0.5.1` → `web-jwt@0.5.2`
  - `web-rest@0.6.1` → `web-rest@0.6.2` (lock resolves `web-jwt@0.5.2`)
  - `web-client@0.5.1` → `web-client@0.5.2` (lock resolves `net-tls@0.6.2`)
- Consumer-doc floor refresh: `README.md` and `docs/integration-guide.md` `0.33.58+/ABI 18` → `0.33.83+/ABI 21`, with a note on the match-arm ownership rule.
- Re-minted all three `drift/*.author-claim` (new SCIs) and re-resolved `drift/lock.json` via `just reseal`; `drift trust check` green on all three.
- Validation under the staged toolchain `drift-0.33.83+abi21`:
  - `just test` — full suite green (unit/e2e plain + ASAN + memcheck; `client-https-e2e` against `net-tls@0.6.2`; `consumer-check` 30/30 against freshly published `.zdmp` 0.5.2/0.6.2/0.5.2)
  - `just stress` — all scenarios pass (REST concurrency, TLS contamination, pool-stale; + memcheck pass over the client scenarios)
  - `just perf-smoke` — informational; `drift_rest_ratio` 1.32/1.35 (two runs) missed its internal 1.40 gate, same signature as the 2026-06-26 environment-attributed miss (powersave governor on all cores, plus a long-running foreign process pinning one core at 100% — host not idle; Drift-side numbers quantized identical across runs, and above the 1.26 recorded then). `drift_raw_ratio` 0.94 and `drift_framework_ratio` 0.54 pass. Worth one re-run on a genuinely idle host before certification sign-off.

## 2026-07-18

- Perf-gate `framework_cost` threshold raised 1.92 → 2.11, accepting drift attributed to toolchain/host measurement conditions (interim; superseded by the full re-sample and tightening on 2026-07-26 below).

## 2026-07-26

- Investigated the 20260726-124202 cert-run perf failure on `drift-0.33.88+abi22` (`framework_cost` 2.13 > 2.11) and pinned attribution to the compiler, not drift-web:
  - microbench decomposition showed `http.parse_request` +56% and route matching +73% under the ABI-22 RcBytes `String` representation, while byte-level scans got 6× faster
  - root cause was found upstream (drift-lang `6921f01a`): a per-call `getenv("DRIFT_STR_TRACE")` in `drift_string_release`, fixed in `0.33.89` — String materialization returned to exact 0.33.87 parity
  - findings shared with the compiler team as `work/string-lifecycle-cost-0.33.88/FINDINGS.md`
- Realigned the `web.rest` string hot path to the new byte-scan idiom on `drift-0.33.89+abi22` (dual-track with the upstream fix, keeping the wins):
  - `router.drift`: offset-based `match_route_path` / `extract_path_params_path` — no per-request segment allocations; exact `split_path` parity (including skipped empty segments); old API retained; new matcher ~10 ns/call vs 149 ns before
  - `app.drift`: dispatch matches on `req.path` directly; param extraction uses a `mem.replace` path swap-out
  - `http.drift`: removed a wasted per-header-value `_dup_string` copy; query params parsed straight from raw bytes (`_parse_query_bytes`), dead helpers removed
  - added router parity coverage in `packages/web-rest/tests/unit/router_path_match_test.drift` (runs all lanes)
- Bumped published versions: `web-rest@0.6.2` → `web-rest@0.6.3`; `web-client@0.5.2` → `web-client@0.5.3`. The web-client bump pins the pattern: web-jwt/web-rest sources compile INTO web-client, so web-client must bump whenever those sources change or consumer-check trips "same identity claim, different bytes". Claims re-minted, lock re-resolved.
- Perf-gate thresholds fully re-sampled (`tools/perf_baseline_sample.sh`, 20 runs on staged 0.33.89 + realigned source; threshold = max × 1.15) and tightened: framework 2.11 → 1.95, rest 0.88 → 0.84, raw 1.37 → 1.22.
- Validation under the staged toolchain `drift-0.33.89+abi22`:
  - `just test` — full suite green (plain + ASAN + memcheck; https-e2e; consumer-check)
  - `just stress` — all scenarios pass
  - `just perf` — PASS: framework 1.61, health 185,185 rps (+26% over the failing 0.33.88 state; staged now faster than certified); informational `drift_rest_ratio` 1.48 ≥ 1.40 passed for the first time on record

## 2026-07-30

- Migrated to staged toolchain `drift-0.33.91+abi22` (reject-redundant-call-borrows):
  - ~2,280 argument-borrow deletions across `src/`, tests, and examples — when a parameter is declared `&T`/`&mut T`, the call site now passes the value bare; migration was compiler-span-driven with sweeps iterated to convergence (0 mut-rvalue bindings, 0 mode-only overload conflicts, 0 workarounds)
  - staged `net-tls@0.6.3`
  - shipped docs migrated to the bare-call spelling; consumer floor `0.33.83+/ABI 21` → `0.33.91+/ABI 22` with the ABI-21-must-rebuild note (ABI 22 changed the `String` representation)
  - examples fixed for pre-existing gaps (`pub fn main`, expression-form return, stale `utc_unix_millis` reference)
  - review fixes: README dev setup now exports `DRIFT_TOOLCHAIN_ROOT`/`DRIFT_PKG_ROOT` (not `DRIFTC`), stale `&`-spelling comments in `router.drift` + `rest_or_throw_test`, `project-setup.md` `pub fn main`
- Bumped published versions (patch): `web-jwt@0.5.2` → `0.5.3`, `web-rest@0.6.3` → `0.6.4`, `web-client@0.5.3` → `0.5.4`. Claims re-minted, lock re-resolved (`web-jwt@0.5.3`, `net-tls@0.6.3`).
- Adopted certify-lane dependency derivation per build-orchestrator 043815Z: new `tools/cert_deps.py` shim (drift-workflows reference shape) — strict lane reads the committed lock, certify lane execs `drift lock emit --source-rebuild`.
- Validation under the staged toolchain `drift-0.33.91+abi22`:
  - `just test` — full suite green (plain + ASAN + memcheck; https-e2e; consumer 30/30)
  - `just stress` — all scenarios pass
  - `just perf` — PASS at parity with the 0.33.89 baselines (raw 1.00, rest 0.65, fw 1.61)
  - `just trust-check` — green

## 2026-08-05

- Adopted staged toolchain `drift-0.35.0+abi22` (pre-cert; MariaDB is the release train's named initial adopter — drift-web adopted opportunistically):
  - **zero source changes required** — the 0.35.0 lambda overhaul (unified lambda return typing, stored-capturing-lambda v1 contract requiring `core.callbackN(...)` for escaping captures, unqualified `Ok(...)` moving to ordinary `core.Result` variant resolution, divergent-body lowering) does not bite this codebase: stored captures already use the `callbackN` wrappers and Result construction is fully qualified throughout
  - no `LANGUAGE_BUG` findings; full sweep (175 executor builds, stress/perf builds, inline https-e2e compile, all consumer programs) compiled clean on first pass
- Lock re-resolved against the staged package root: `net-tls@0.6.3` → `net-tls@0.6.4`; lock `sha256` matches the 0.6.4 cert-claim canonical artifact hash; `just lock-check` (strict) up-to-date.
- Bumped published versions (patch — compiler floor moved; published versions stay immutable): `web-jwt@0.5.3` → `0.5.4`, `web-rest@0.6.4` → `0.6.5`, `web-client@0.5.4` → `0.5.5`. Claims re-minted via `just reseal` (lock resolves `web-jwt@0.5.4`, `net-tls@0.6.4`); `drift trust check` green on all three.
- Consumer-doc floor refresh: `README.md` and `docs/integration-guide.md` `0.33.91+` → `0.35.0+` (ABI 22 notes unchanged — still accurate).
- Validation under the staged toolchain `drift-0.35.0+abi22`:
  - `just test` — full suite green, run both pre- and post-reseal (unit/e2e 175/175 plain + ASAN + memcheck; `client-https-e2e` against `net-tls@0.6.4` both lanes; `consumer-check` 30/30 against freshly staged 0.5.4/0.6.5/0.5.5)
  - `just stress` — all scenarios pass (REST concurrency, TLS contamination, pool-stale; + memcheck pass over the client scenarios)
  - `just perf` — PASS: raw 1.00 (≤ 1.22), rest 0.68 (≤ 0.84), framework 1.69 (≤ 1.95); small framework drift vs the 0.33.91 parity numbers (1.61 → 1.69), well inside the gate
- Side observation: standalone `just build <artifact>` fails dep resolution because the recipe passes no `--package-root` (gate paths do); pre-existing, not 0.35.0-specific.

## 2026-12-27

- Adopted staged toolchain `drift-0.40.0+abi23` (pre-cert), coming from `0.35.0+abi22`:
  - **zero source changes required** — the 0.40.0 ownership rules (`E_OWNED_FIELD_COPY` on a by-value read of a non-Copy field of an owned value; no implicit copy of a non-Copy value) reject nothing in the library, test or example sources; the compiler team's own type-check of this repository agrees
  - ABI 22 → 23, so every package and its dependencies must be rebuilt
- Lock re-resolved against the staged package root with `drift prepare`: `net-tls@0.6.4` → `net-tls@0.6.5` (no API change); lock `sha256` matches the 0.6.5 cert-claim artifact hash.
- Bumped published versions (patch — ABI rebuild; published versions stay immutable): `web-jwt@0.5.4` → `0.5.5`, `web-rest@0.7.0` → `0.7.1`, `web-client@0.5.5` → `0.5.6`. Claims re-minted via `just reseal`; `drift trust check` green on all three.
- Consumer-doc floor refresh: `README.md` and `docs/integration-guide.md` `0.35.0+` / ABI 22 → `0.40.0+` / ABI 23, with the ABI-22-must-rebuild note.
- Project coordination moved to Baton v12: `AGENTS.md` gains a "Working with Baton" section; `work/scratch/` is git-ignored.
- Validation under the staged toolchain `drift-0.40.0+abi23`, 4 CPUs, one gate at a time, after the reseal:
  - `just test` — PASS: 200/200 executor jobs (80 builds, 120 runs: plain + ASAN + memcheck); `client-https-e2e` against `net-tls@0.6.5` both lanes; `consumer-check` 33/33 jobs against freshly staged packages
  - `just stress` — PASS: REST concurrency, TLS contamination, pool-stale, plus the memcheck pass over the client scenarios
  - `just perf` — PASS: raw 1.00 (≤ 1.22), rest 0.78 (≤ 0.84), framework 1.56 (≤ 1.95). One run on a shared, non-idle host pinned to 4 CPUs; `rest_cost` is above the 2026-07-26 sample maximum (0.73), so re-measure it on an idle host before reading it as a regression
