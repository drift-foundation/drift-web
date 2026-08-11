# EXECUTION — Phase B slice (parent feature), ready to run on explicit GO

Status: **implementation-ready; awaiting Slawomir's explicit GO.** Nothing here has been applied.
Everything below is outside `work/finding-*/` and therefore gated by the directory boundary.

**Scope: Phase B only** — `RestError` header carriage, the `error_envelope` decode boundary, the
422/503 status vocabulary, consumer coverage, and the 0.7.0 release step. Phase A (shared validation,
`Response` encapsulation, serializer accessors, close propagation) is the child's:
`findings/finding-response-connection-header-duplication/EXECUTION.md`.

**Phase B does not start until the child is reviewed and closed.**

Signatures and line anchors are **Confirmed** against HEAD `3619abe` / web-rest 0.6.5 unless marked
otherwise. Patch *shapes* are **Proposed**.

## 1. Exact affected-file list (Phase B)

| File | Change |
|---|---|
| `packages/web-rest/src/headers.drift` | (Phase A creates it) — gains the ordered encode/decode helpers and the shared decode-and-validate boundary |
| `packages/web-rest/src/errors.drift` | required `headers_json: String`; `with_error_header`; `EVENT_UNAVAILABLE` |
| `packages/web-rest/src/response.drift` | `error_envelope` decodes and validates `headers_json`, copying validated pairs into the private header storage |
| `packages/web-rest/src/http.drift` | `_reason_phrase` gains `422 Unprocessable Content` and `503 Service Unavailable` |
| `packages/web-rest/src/app.drift` | `_dispatch_throws` carries `headers_json` through the caught `RestError`; six typed-event conversions initialize `"[]"` |
| `packages/web-rest/src/lib.drift` | export `with_error_header`, `EVENT_UNAVAILABLE` |
| `packages/web-rest/tests/unit/error_headers_test.drift` | **new** |
| `packages/web-rest/tests/e2e/rest_error_headers_test.drift` | **new** |
| `tests/consumer/rest_error_headers_test.drift` | **new**, plus consumer-plan registration |
| `packages/web-rest/tests/unit/validation_test.drift` | **existing test — separately gated**; two literals at `:226`, `:249` need the new field |
| `tools/emit_test_plan.py` | register the new consumer test in `CONSUMER_TESTS` (`:210-214`) |

Release artifacts, named exactly (one step, after both phases):

| File | Change |
|---|---|
| `drift/manifest.json` | web-rest `0.6.5` → `0.7.0`; add `packages/web-rest/src/headers.drift` to the web-rest `modules` list |
| `drift/lock.json` | **generated** — re-resolved, never hand-edited |
| `drift/web-rest.author-claim` | re-minted for the new bytes |
| `docs/effective-web-rest.md` | refresh status to 0.7 and document the new public surface — see §6.2. **A declared web-rest manifest asset**, so its bytes must be final *before* the author claim is minted |
| `history.md` | new chronological 0.7.0 entry after implementation, which must also supersede the false 2026-07-26 web-client rule at `:403` — see §6.2 |

`docs/integration-guide.md` and `README.md` need no change unless implementation creates a broader
consumption or setup change.

## 2. Representation

    // errors.drift
    pub error RestError {
        status: Int,
        event: String,
        tag: String,
        message: String,
        fields_json: String,
        headers_json: String,     // NEW — canonical ordered encoding, "[]" when empty
    }

Encode/decode helpers live in `headers.drift` beside the validation policy, **not** in
`errors.drift` — `error_envelope` lives in `response.drift`, so an `errors.drift`-owned decoder
would give `response.drift` two entry points into the same contract. Signatures and the compiled
proof of the `std.json` shape (eight rejection inputs; `[]` is the success case) are in
`repro/headers-codec/README.md`; the module boundary itself is compiled in
`repro/headers-codec/carrier-boundary/`:

    pub struct HeaderPairs {
        keys: Array<String>,      // PRIVATE
        values: Array<String>,    // PRIVATE
    }
    pub struct DecodedHeaders {
        pub ok: Bool,             // PUBLIC
        pub pairs: HeaderPairs,   // PUBLIC
    }
    pub fn new_header_pairs() nothrow -> HeaderPairs
    pub fn push_header_pair(p: &mut HeaderPairs, name: String, value: String) nothrow -> Void
    pub fn header_pair_count(p: &HeaderPairs) nothrow -> Int
    pub fn header_pair_name(p: &HeaderPairs, i: Int) nothrow -> &String
    pub fn header_pair_value(p: &HeaderPairs, i: Int) nothrow -> &String
    pub fn encode_header_pairs(p: &HeaderPairs) nothrow -> String
    pub fn decode_header_pairs(text: &String) nothrow -> DecodedHeaders

Field visibility is the load-bearing part and is **Observed**, not assumed. `DecodedHeaders.ok` and
`.pairs` are public so both consumers can branch and reach the pairs; `HeaderPairs`' arrays are
private so foreign code cannot construct or mutate them. Access is by borrowed accessor, and the
only way to add is `push_header_pair`, which takes a name and a value together — so length equality
holds by construction. Compiled from a second module: the consumer branches, counts, walks,
rebuilds, and encodes; foreign construction with mismatched lengths and foreign mutation of a
private array are both rejected with `E-PRIVATE-FIELD`.

`encode_compact` is used **without** a `JsonConfig`: no config is needed because arrays already
preserve insertion order. (Object-key ordering — what `add_field`'s `OrderedLexUtf8` governs — does
not affect array elements. An earlier draft claimed the config would reorder headers; that was
wrong, corrected on reviewer challenge.)

**Observed** (parent `PLAN.md` §1, `repro/projectability-matrix/`): a `pub error` field must be a
projectable scalar. `Array`, wrapper structs, and `Optional` are all rejected with
`E_PUB_ERROR_FIELD_NOT_PROJECTABLE`, and `pub error` fields take **no defaults**. So an encoded
`String` is the only available shape, and `"[]"` must be supplied explicitly at **every**
construction site:

- `errors.drift::rest_error` (`:40-42`)
- `app.drift::_dispatch_throws` — the `RestError` reconstruction (`:314`) copies `e.headers_json`;
  the six typed-event conversions (`:315-326`) initialize `"[]"`; the two catch-all fallbacks
  (`:328`, `:330`) go through `rest_error` and inherit it
- `packages/web-rest/tests/unit/validation_test.drift:226,249` — gated

Encoding: a JSON array of two-element `[name, value]` arrays. Order and duplicates survive exactly,
which is what `Set-Cookie` needs. Empty is `"[]"`, never `""`.

    pub fn with_error_header(err: &mut RestError, key: String, value: String) nothrow -> core.Result<Void, headers.HeaderError>

Same `headers.drift` policy as `Response` — one validation module, no second policy.

### 2.1 Facade exports, pinned

**Confirmed:** `lib.drift` does not alias `errors.drift` — it *re-declares* the event constants as
literals (`:135-136`, e.g. `pub const EVENT_INTERNAL: String = "internal";`) and re-exports the rest
through thin wrappers. So:

    // errors.drift
    pub const EVENT_UNAVAILABLE: String = "unavailable";

    // lib.drift — added to the export list AND re-declared, matching the existing pattern
    pub const EVENT_UNAVAILABLE: String = "unavailable";

    // lib.drift — type alias + wrapper
    pub type HeaderError = headers.HeaderError;
    pub fn with_error_header(err: &mut RestError, key: String, value: String) nothrow -> core.Result<Void, HeaderError> {
        return errors.with_error_header(err, key, value);
    }

The constant is deliberately declared in **both** modules. Refactoring all the constants to alias
`errors.drift` would be tidier but expands this slice's blast radius across every event constant and
every consumer of the facade; that is a separate change, not a rider on this one.

## 3. Malformed existing `headers_json` — settled

`RestError` is publicly constructible, so `headers_json` can hold anything. Two different rules,
deliberately:

**Structural validity is not sufficient — the decode boundary validates semantics too.** A directly
constructed `RestError` can carry perfectly well-formed JSON whose existing pair has an invalid or
reserved name, or a value containing CR, LF, or NUL. If the boundary only checked JSON shape,
`with_error_header` could decode that state, append one valid pair, and faithfully re-encode the
unsafe one. So `decode_header_pairs` runs `headers.validate_header` over **every** decoded pair, and
its `ok` means structurally *and* semantically valid. There is no shape-only success, and raw
encoded bytes are never preserved merely because their JSON parses.

That single boundary is what both consumers use — the policy exists once.

**`with_error_header` — permissive, matching `add_field`.** If the current `headers_json` fails that
boundary for **any** reason (malformed JSON, wrong shape, ragged pair, non-string element, invalid
name, invalid value, or reserved name), **rebuild from an empty ordered list** and append the
validated new pair. Prior entries are dropped.

This is not invention; it is the existing precedent. **Confirmed:** `errors.drift::add_field`
(`:63-79`) starts from `json.new_object()`, and on a parse failure simply keeps that empty object
before setting the new key — malformed prior state is silently discarded. Matching it keeps one
mental model across the two mutators. The new pair is always validated before it is appended, so a
rebuild can never produce invalid state.

The **new pair is validated first**. If it is invalid or server-owned, return the observable
`HeaderError` without parsing, rebuilding, or otherwise changing `err.headers_json`; the prior bytes
must remain exactly unchanged. Rebuild-from-empty is available only after the new pair is valid.

**`error_envelope` — strict.** Any structurally or semantically invalid state — malformed JSON, a
non-pair entry, an invalid name, a CR/LF/NUL value, or a reserved name — yields the safe 500 defined
in §4 with zero application headers. No partial application: all validated pairs, or none.

Precedent for the strict side too: `response.drift::_safe_fields_json` (`:38-50`) already falls back
to `"{}"` when `fields_json` is not a JSON object, and its comment says exactly why — `pub error`
means callers can construct anything.

## 4. The safe 500, specified exactly

So it cannot be implemented recursively or inconsistently:

| Field | Value |
|---|---|
| status | `500` |
| event | `EVENT_INTERNAL` (`"internal"`, `errors.drift:37`) |
| tag | `TAG_INTERNAL_ERROR` (`"internal-error"`, `errors.drift:38`) |
| fields | `{}` |
| event_id | the **current** `event_id` passed into `error_envelope` — not a new one |
| application headers | **zero** |
| body | the standard envelope shape, byte-identical to today's for these values |

Built directly, **not** by recursing through `error_envelope` with a fresh `RestError` — that path
would be re-entrant and could itself carry a malformed `headers_json`.

## 5. Phase B test coverage

| Assertion | Target |
|---|---|
| headerless `RestError` → envelope bytes and empty-header behavior byte-identical to today | `error_headers_test.drift` |
| one attached header emitted; multiple preserve order and duplicates | `error_headers_test.drift` |
| `with_error_header` returns `Result::Err` with the correct tag for invalid name, invalid value, reserved name | `error_headers_test.drift` |
| every invalid new-pair case leaves the prior `headers_json` byte-for-byte unchanged | `error_headers_test.drift` |
| `with_error_header` on malformed prior `headers_json` rebuilds from empty and succeeds | `error_headers_test.drift` |
| `error_envelope` with malformed `headers_json` → the exact §4 safe 500, current event_id, no headers | `error_headers_test.drift` |
| defensive direct construction: `headers_json` set to `""`, a scalar, an object, a ragged array | `error_headers_test.drift` |
| **structurally valid** list whose pair has an invalid name → `with_error_header` discards it and appends to an empty list; `error_envelope` yields the safe 500 | `error_headers_test.drift` |
| **structurally valid** list whose pair has a CR, LF, or NUL value → same two behaviors | `error_headers_test.drift` |
| **structurally valid** list whose pair has a reserved name (e.g. `Content-Length`) → same two behaviors | `error_headers_test.drift` |
| live 503 + `Retry-After` on the `Result::Err(RestError)` route: exact `503 Service Unavailable` status line, exactly one header with the expected value, standard envelope, no framing duplication | `rest_error_headers_test.drift` |
| the same exact wire assertions through a **thrown** `RestError` crossing `_dispatch_throws` | `rest_error_headers_test.drift` |
| exact `422 Unprocessable Content` reason phrase on the status line | `rest_error_headers_test.drift` |
| typed events (`RestBadRequest` etc.) convert headerless | `rest_error_headers_test.drift` |
| facade-only usage compiles; `HeaderError` matchable by a consumer | `tests/consumer/rest_error_headers_test.drift` |

## 6. Release step (once, after both phases)

1. `drift/manifest.json` → web-rest `0.7.0`, plus `headers.drift` in its module list. web-client is
   **not** bumped by default — see §6.1, Open for Slawomir.
2. **Finalize `docs/effective-web-rest.md` first** (§6.2) — it is a declared asset, so its bytes feed
   the source content id. Then re-mint the affected author claims and re-resolve the lock — never
   hand-edit `drift/lock.json`.
3. `just test`, `just stress`, `just perf-smoke`, `just trust-check`.
4. `history.md`: new chronological 0.7.0 entry, including the correction to the 2026-07-26
   web-client rule (§6.2). Written after merge, per `docs/project-setup.md:226`.
5. 0.7 break notes covering: `RestError` gains a required field (direct constructors break);
   `with_response_header` becomes `Result`-returning; `Response` header arrays become private;
   reserved header names are rejected observably; `Content-Type` is reserved, which makes an
   existing limitation explicit rather than adding one.

### 6.2 Release documentation — resolved from repository evidence

An earlier draft left this **Open**, on my reading that `history.md` was toolchain history. That was
wrong, and I verified the reviewer's correction rather than taking it:

- **Confirmed** — `docs/project-setup.md:226`: *"### history.md — Chronological changelog of
  completed work. Organized by date, then by category (tooling, tests, implementation, validation).
  Written after work is merged, not during."* It is this project's changelog, and it records every
  web-rest release.
- **Confirmed** — `drift/manifest.json` declares web-rest's assets as `docs/integration-guide.md`,
  `docs/effective-web-rest.md`, `docs/effective-web-jwt.md`, `README.md`. So
  `docs/effective-web-rest.md` is an artifact **asset**, and `compute_artifact_source_content_id`
  hashes `asset_paths`. **Sequencing consequence:** the doc bytes are an SCI input, so the guide
  must be final *before* `just author-claim web-rest` runs. Writing docs after minting would produce
  a claim that does not cover the shipped bytes.

**`docs/effective-web-rest.md`** — refresh status to 0.7 and document: the Result-returning
validated response-header API; the server-owned close API; `with_error_header`; `EVENT_UNAVAILABLE`
and the 422/503 reason phrases; reserved-name and error-tag behavior; and that both the returned and
thrown error routes preserve headers.

**`history.md`** — add the completed 0.7.0 entry after implementation (feature + `CORE_BUG` +
validation), and in that new entry explicitly supersede the false rule recorded at `:403`:

> "The web-client bump pins the pattern: web-jwt/web-rest sources compile INTO web-client, so
> web-client must bump whenever those sources change or consumer-check trips 'same identity claim,
> different bytes'."

That is disproved by the two citations in §6.1. Correct it in the **new** entry with the canonical
SCI evidence and leave the 2026-07-26 entry standing as historical record — the file is a
chronological log written after merge, so silently rewriting a past entry would destroy the record
rather than correct it.

Worth noting plainly: the same wrong claim was in my agent memory *and* in this repository. I
corrected the memory copy (disclosed in `PROGRESS.md`); the repository copy is Phase B work and
stays gated with everything else.

### 6.1 The web-client bump — RETRACTED as a requirement; Open for Slawomir

I previously argued this was mandatory. **The reviewer challenged it and is right; I withdraw the
claim.** Recording the reasoning because the wrong version is written down in a project memory and
in the 0.6.3-era history, and it will be believed again otherwise.

My argument was that `tools/emit_test_plan.py:40-41` compiles web-rest and web-jwt sources into
web-client via `--src-root`, so web-rest byte changes must invalidate web-client's identity. Two
independent checks say that reasoning does not reach the published artifact:

- **Confirmed** — `tools/run-consumer-tests.sh` builds the consumer fixtures with `drift deploy`
  from the manifest, and states it outright: *"These tests do NOT compile package source into the
  test binary. They consume signed .zdmp artifacts built from the current repo, exactly as a
  downstream consumer would."* The `--src-root` co-sources belong to the **`test` gate's** web-client
  test binaries, not to the published artifact.
- **Confirmed** — `compute_artifact_source_content_id`
  (`/home/sl/src/drift-lang/lang/driftc/packages/source_content_id.py:338`) hashes the manifest
  artifact's identity, version, declared `module_paths`, `package_deps`, native deps, and assets.
  `drift/manifest.json` declares web-client with only its own ten modules and a net-tls dependency —
  no web-rest path, no web-rest dep.

So a web-rest-only source change does not alter web-client's source content id, and the reviewer's
reading of commit `ea3aa80` is correct: its web-client SCI changed because the *version* changed,
which is itself an SCI input. That episode proves a bump happened, not that one was required.

**Status: Open for Slawomir's decision** — a discretionary coordinated-release choice, not a
technical requirement. Phase B does **not** depend on it. The release-artifact table in §1
deliberately omits web-client; if he decides to bump it, add `drift/manifest.json` (web-client
0.5.5 → 0.5.6, a patch bump per repository policy) and `drift/web-client.author-claim` to that table.


## 7. DriftQuery completion handoff

The requester needs the **certified release and its version** to repin; their 0.10.0 migration is
blocked until it exists. On certification, send `dq.implementer` (their scoped address — not a
broadcast): the certified web-rest version; the public `with_error_header` and response-header
signatures; every `HeaderError` tag; the reserved-name policy; `EVENT_UNAVAILABLE = "unavailable"`;
the exact 422/503 reason phrases; confirmation that both returned and thrown routes carry headers;
the focused/full/stress/perf/trust results; and the original DQ request
`dq.source:work/report-output-contracts/web-rest-error-header-request.md` plus SHA-256
`a4eee838cf339063b9662cc9c9d33ce1b31905b9434d3ecfee04b2fd1bf33dc2`.

Web-rest owns public-route coverage only. Do not add a DQ-specific executor wedge, serve flag, or
downstream-only test seam; DriftQuery owns its later deterministic live-503 seam.

## 8. Gates still closed

1. **Directory boundary** — everything here is outside `work/finding-*/`; needs explicit GO.
2. **Child first** — Phase B does not start until the child finding is reviewed and closed.
3. **Existing-test edit** — `validation_test.drift:226,249`, a separate Phase B gate that has not
   been requested or granted.
