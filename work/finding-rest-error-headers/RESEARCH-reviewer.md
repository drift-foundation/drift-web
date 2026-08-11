# Reviewer research — RestError application response headers

Research date: 2026-08-07 UTC

Role: `web.reviewer`. This is planning evidence, not an implementation specification. K remains free to disprove or replace the recommendations below; contrary evidence belongs in implementer-owned `PROGRESS.md` and the reconciled decision belongs in `PLAN.md`.

## Baseline and classification

- **Observed:** current HEAD is `3619abe` (`clean up`). Its parent is the DQ-request baseline `81924e6`; the intervening commit removes old work/mailbox artifacts and changes no `packages/**` source. The request's source diagnosis therefore remains current.
- **Confirmed:** this is a cross-team feature request, not a `CORE_BUG`. Existing behavior never promised error-carried headers. The requested failing-first order still applies as an acceptance contract.
- **Confirmed:** this repository has no refactor-trigger registry beyond the generic instruction in `AGENTS.md`; no trigger entry applies to this feature.

## Producer and consumer paths

- **Confirmed:** `packages/web-rest/src/errors.drift::RestError` has five required public error fields: `status`, `event`, `tag`, `message`, `fields_json`. `rest_error` is the normal producer; two existing unit scenarios directly construct the public shape defensively.
- **Confirmed:** `packages/web-rest/src/response.drift::error_envelope` is the returned-error consumer and always constructs empty response header arrays.
- **Confirmed:** `packages/web-rest/src/app.drift::_dispatch_throws` is a second producer. A caught `RestError` is reconstructed field by field. The six typed REST events intentionally reconstruct headerless `RestError` values.
- **Confirmed:** `packages/web-rest/src/http.drift::serialize_response_string` emits server-owned `Content-Type`, `Content-Length`, and `Connection`, then appends `Response.header_keys/header_values` verbatim. There is no last-line validation, so direct public `Response` construction can bypass any mutator-level policy.
- **Confirmed:** `packages/web-rest/src/response.drift::with_response_header` returns `Void` and appends without validation. The facade in `lib.drift` mirrors it.
- **Confirmed:** `_reason_phrase` lacks 503 and currently emits `Unknown`; a live 503 acceptance case should pin `Service Unavailable` while this path is being added.

## Compatibility facts

- **Observed:** direct `RestError(...)` construction exists in `validation_test.drift` (two defensive cases) and throughout internal `_dispatch_throws`. Adding a required representation field is a source-shape break.
- **Inferred, strong:** no sound source-compatible side channel is apparent. A global identity map would not survive value copies, moves, throws, or deterministic destruction safely; hiding headers in `fields_json` would conflate two public contracts and introduce collision/escaping semantics. Either would be semantic masking, not an owned representation.
- **Recommended:** plan web-rest **0.7.0** and add owned header state to `RestError`. This is the honest SemVer result, not merely the requester's preference.
- **Observed:** the pinned planning spike at `repro/pub_error_array_projection.drift` fails on `driftc 0.35.0+abi22` with `E_PUB_ERROR_FIELD_NOT_PROJECTABLE`: `Array<String>` fields cannot participate in compiler-synthesized `Diagnostic` projection for a `pub error`. This is a supported language constraint, not a `CORE_BUG`.
- **Recommended representation:** add one required, projectable `headers_json: String` field containing canonical JSON for an ordered array of name/value entries. String projection is already proven by `fields_json`; the JSON array preserves insertion order and duplicates. `rest_error` initializes it to `"[]"`; `_dispatch_throws` copies it for caught `RestError`; typed REST events initialize it headerless.

## Shared validation recommendation

- **Recommended:** one internal `web.rest.headers` module should own name/value validation, case-insensitive server-owned-name rejection, and append helpers. Both public mutators call it; neither surface should invent a second policy.
- **Recommended public failure:** a `pub error HeaderError { tag, name }` (final name/schema to agree) carried by `Result<Void, HeaderError>`. Stable tags should distinguish `invalid-header-name`, `invalid-header-value`, and `server-owned-header`. The rejected name is useful machine context; do not echo an invalid value into diagnostics.
- **Recommended name grammar:** non-empty ASCII RFC field-name token (`tchar`) only: alphanumeric plus `!#$%&'*+-.^_`|~`.
- **Recommended value grammar:** reject NUL, CR, LF, every other C0 control except HTAB, and DEL. Permit SP/VCHAR and UTF-8 bytes above ASCII. This is stricter than the request's minimum CR/LF/NUL rule and prevents response splitting/control injection.
- **Recommended reserved names, ASCII case-insensitive:** at minimum `Content-Length`, `Transfer-Encoding`, and `Connection`; also reserve the fields this server owns or that are hop-by-hop: `Content-Type`, `Keep-Alive`, `TE`, `Trailer`, `Upgrade`, `Proxy-Authenticate`, `Proxy-Authorization`, and `Server`. K should verify the final list against RFC 9110 §§5.1/7.6.1 and RFC 9112 message-framing rules before freezing it.
- **Recommended duplicate/order semantics:** append-only; preserve insertion order and duplicates exactly, matching today's `Response` arrays and allowing repeated `Set-Cookie`.

## Existing interaction that must be planned, not surprised

- **Observed:** eight cookie e2e handlers call `with_response_header(..., "Set-Cookie", ...)`; all are valid and should remain behavior-compatible. They currently discard the return value, which remains legal if the mutator becomes Result-returning, but consumer examples/docs should demonstrate observable handling.
- **Observed:** `packages/web-client/tests/e2e/pool_framing_test.drift::_close_handler` sets `Connection: close` through the application mutator. The new contract must reject this. Do not special-case it. The test must instead use a server-owned close facility or a narrow raw-server fixture so it still tests client pool behavior without granting applications framing control.
- **Observed:** changing the required `RestError` shape forces the two existing defensive literal fixtures to initialize the new field. Repository policy requires explicit user confirmation before editing existing tests; this is a plan gate.
- **Inferred:** changing only the mutator is insufficient for a security contract while `Response` fields remain public. The emission path needs a defensive validation decision for directly constructed responses. A safe failure must never splice invalid bytes; silent dropping would violate the requested observable-failure spirit. The reconciled plan should choose either a Result-returning internal serializer mapped to a safe framework error, or a representation change that prevents unvalidated public construction.

## Proposed failing-first regression boundaries

1. Add a new public-facade unit target (do not initially edit existing tests) covering headerless parity, one header, ordered duplicates, valid `Set-Cookie`, invalid/empty names, CR/LF/NUL/control values, case-insensitive reserved names, `EVENT_UNAVAILABLE`, and defensive malformed representation.
2. Add a new live listener target with two routes: `Result::Err(RestError)` and thrown `RestError`. Both return 503, exact standard envelope, and `Retry-After`; the thrown route proves `_dispatch_throws` preservation. Assert one wire header and no duplicate/forbidden framing fields.
3. Add consumer compile/run coverage using only the `web.rest` facade and observable matching on `HeaderError`.
4. Run the narrow new target before source changes and record the expected compile failure as RED. Only then implement.

## Suggested affected-file boundary

- New: `packages/web-rest/src/headers.drift` (or equivalent), new unit/live/consumer regression files.
- Modify: `errors.drift`, `response.drift`, `app.drift`, `http.drift`, `lib.drift`, `drift/manifest.json`, `drift/web-rest.author-claim`, `drift/lock.json`, and public web-rest documentation.
- Expected existing-test interaction: two direct-literal fixtures in `validation_test.drift`; the `pool_framing_test.drift` close setup. No other existing test should need semantic adjustment.

## Verification commands to freeze in PLAN.md

- Failing-first and focused reruns via `just check-one <new-test-path>` where supported.
- Full `just test` (plain, ASAN, memcheck, consumer and live e2e coverage).
- `just stress`.
- `just perf-smoke` (error path is cold, but response serialization changes).
- Version/reseal workflow for web-rest 0.7.0, followed by `just trust-check`.
