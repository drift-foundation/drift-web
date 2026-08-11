# EXECUTION — Phase A slice, authorized for implementation

Status: **authorized by Slawomir through Baton on 2026-08-11.** Nothing here had been applied when
authorization was recorded. The authorization covers the complete Phase A slice below, including
the existing `pool_framing_test.drift` edit.

**Scope: Phase A only** — shared header validation, `Response` encapsulation, serialization
accessors, close propagation, and the tests that pin them. Phase B (`RestError.headers_json`,
`with_error_header`, `error_envelope` decoding, `EVENT_UNAVAILABLE`, the 503 reason phrase,
`errors.drift`, `app.drift`) belongs to the parent — see `../../EXECUTION.md`.

Signatures and line anchors are **Confirmed** against HEAD `3619abe` / web-rest 0.6.5 unless marked
otherwise. Patch *shapes* are **Proposed**; where a shape depends on a language rule, that rule was
compiled rather than assumed and is marked **Observed**.

## 1. Exact affected-file list (Phase A)

Product source, all under `packages/web-rest/src/`:

| File | Change |
|---|---|
| `headers.drift` | **new** — name grammar, value grammar, reserved-name set, `HeaderError`, one validate entry point |
| `response.drift` | header arrays + close flag become module-private; `with_response_header` returns `Result`; add `close_response_connection`; add read accessors; initialize the close flag at both construction sites |
| `http.drift` | `serialize_response_string` reads headers through accessors |
| `server.drift` | `_dispatch_to_bytes` returns a carrier of bytes + `close_after`; caller applies one boolean to both wire and socket |
| `lib.drift` | re-export `HeaderError` and `close_response_connection`; update the `with_response_header` wrapper's return type |

Tests:

| File | Change |
|---|---|
| `packages/web-rest/tests/e2e/response_header_framing_test.drift` | **already written**, preserved untouched, RED observed — see `support/` |
| `packages/web-rest/tests/unit/header_validation_test.drift` | **new** — owns every observable `Result`/`HeaderError` assertion (§5) |
| `packages/web-rest/tests/e2e/server_owned_close_test.drift` | **new** — positive close case; compile-RED until the API exists |
| `packages/web-client/tests/e2e/pool_framing_test.drift` | **existing test — separately gated**; rewrite `_close_handler` (`:50-54`) onto the server-owned API |

Not touched by Phase A: `errors.drift`, `app.drift`, `drift/manifest.json`, `drift/lock.json`,
claims, docs. The 0.7.0 version bump and reseal happen once, after Phase B.

## 2. Current signatures being changed (Confirmed)

    // response.drift:14-19
    pub struct Response {
        pub status: Int,
        pub body: String,
        pub header_keys: Array<String>,
        pub header_values: Array<String>
    }

    // response.drift:27  — no validation whatsoever
    pub fn with_response_header(resp: &mut Response, key: String, value: String) nothrow -> Void

    // lib.drift:155 — facade mirror
    pub fn with_response_header(resp: &mut Response, key: String, value: String) nothrow -> Void

    // http.drift:333
    pub fn serialize_response_string(resp: &response.Response, conn_close: Bool) nothrow -> String

    // server.drift:491
    fn _dispatch_to_bytes(app_arc: &conc.Arc<app.App>, parsed: http.ParsedRequest,
                          event_id: &String, conn_close: Bool) nothrow -> Array<Byte>

## 3. `headers.drift` — validation API

One entry point taking **both** name and value, so a value rejection can still report the header
name in `HeaderError.name`. A `validate_header_value(value)`-only signature cannot, which is why it
is not used.

    pub error HeaderError { tag: String, name: String }
    // NOTE: both fields are String. Do NOT add Array, Optional, or struct fields —
    // `pub error` fields must be projectable scalars; anything else is rejected with
    // E_PUB_ERROR_FIELD_NOT_PROJECTABLE. Evidence: ../../repro/projectability-matrix/.

    pub fn validate_header(name: &String, value: &String) nothrow -> core.Result<Void, HeaderError>
    pub fn is_reserved_name(name: &String) nothrow -> Bool      // ASCII case-insensitive

    // private grammar helpers, not exported:
    fn _is_tchar(b: Byte) nothrow -> Bool
    fn _valid_name(name: &String) nothrow -> Bool
    fn _valid_value(value: &String) nothrow -> Bool

**Rejection precedence, pinned** — first match wins:

1. invalid name → tag `invalid-header-name`
2. invalid value → tag `invalid-header-value`
3. reserved name → tag `server-owned-header`

`HeaderError.name` always carries the offending header **name**. The invalid **value** is never
copied into the error — that is how the control characters we are rejecting would re-enter a
diagnostic path.

Note that no *exact* reserved name is malformed: every entry in the reserved set is valid `tchar`.
The precedence rule is therefore exercised with a reserved-**looking** but malformed name such as
`Connection:` (trailing colon), which must report `invalid-header-name` — proving grammar rejection
runs before policy matching rather than the two racing.

### Name grammar

Non-empty, ASCII `tchar` only (RFC 9110 §5.6.2): `A-Z a-z 0-9` plus ``! # $ % & ' * + - . ^ _ ` | ~``.
Rejected: empty, space, colon, any byte ≥ 0x80, any C0 control, DEL.

### Value grammar — explicit accept and reject

**Allowed:** the empty value; SP (0x20) anywhere including leading and trailing; HTAB (0x09);
all VCHAR (0x21–0x7E); all bytes ≥ 0x80 (UTF-8 passes through).

**Rejected:** NUL (0x00); CR (0x0D); LF (0x0A); every other C0 control (0x01–0x08, 0x0B, 0x0C,
0x0E–0x1F); DEL (0x7F).

Note leading/trailing SP is *allowed* by this grammar, not stripped. HTTP field values are
semantically trimmed by recipients; silently rewriting an application's value would be a second,
surprising behavior on top of validation.

### Reserved set

ASCII case-insensitive: `Connection`, `Content-Length`, `Content-Type`, `Transfer-Encoding`,
`Trailer`, `TE`, `Upgrade`, `Keep-Alive`, `Proxy-Connection`.
`Set-Cookie` is **not** reserved — duplicates and insertion order preserved.

`Content-Type` is reserved because the serializer hardcodes it, so an application value produces a
second contradicting field by the same mechanism as `Connection` — a live defect, currently latent.
See `FINDING.md`.

## 4. `response.drift`, `http.drift`, `server.drift` — patch shapes

    // response.drift
    pub struct Response {
        pub status: Int,
        pub body: String,
        header_keys: Array<String>,      // private
        header_values: Array<String>,    // private
        close_connection: Bool           // private
    }
    pub fn with_response_header(resp: &mut Response, key: String, value: String) nothrow -> core.Result<Void, headers.HeaderError>
    pub fn close_response_connection(resp: &mut Response) nothrow -> Void
    pub fn response_header_count(resp: &Response) nothrow -> Int
    pub fn response_header_key(resp: &Response, i: Int) nothrow -> &String
    pub fn response_header_value(resp: &Response, i: Int) nothrow -> &String
    pub fn response_wants_close(resp: &Response) nothrow -> Bool

Facade, pinned — `lib.drift` wraps rather than aliases functions, and aliases types:

    pub type HeaderError = headers.HeaderError;
    pub fn with_response_header(resp: &mut Response, key: String, value: String) nothrow -> core.Result<Void, HeaderError> {
        return response.with_response_header(resp, key, value);
    }
    pub fn close_response_connection(resp: &mut Response) nothrow -> Void {
        return response.close_response_connection(resp);
    }

The read accessors are **not** exported from the facade — they exist for `web.rest.http` only.
Exporting them would re-open a read path to header state that applications have no reason to walk.

**Observed**, not assumed: borrowed accessors across a module boundary compile and run with no copy;
a foreign module is rejected both reading a private field and constructing the struct
(`E-PRIVATE-FIELD`). The construction control is what makes option D closed.

`with_response_header` validates first and pushes only on success. `json_response` (`:21-25`) and
`error_envelope` (`:50-73`) are the only two `Response(...)` construction sites in the tree
(**Confirmed**) and both must initialize `close_connection = false`.

`http.drift` — replace the `resp.header_keys.len` / `resp.header_keys[hi]` / `resp.header_values[hi]`
loop (`:358-367`) with the accessor calls. Loop body otherwise unchanged; nothing is copied, so the
hot path keeps its allocation profile.

### The server ownership carrier (§6 of the review)

    // server.drift — private, not exported
    struct DispatchOut {
        bytes: Array<Byte>,
        close_after: Bool,
    }

    fn _dispatch_to_bytes(app_arc: &conc.Arc<app.App>, parsed: http.ParsedRequest,
                          event_id: &String, conn_close: Bool) nothrow -> DispatchOut {
        ...
        val close_after = conn_close or response.response_wants_close(resp_to_write);
        return DispatchOut(bytes = http.serialize_response(resp_to_write, close_after),
                           close_after = close_after);
    }

Caller, replacing `server.drift:314-316`:

    var out = _dispatch_to_bytes(app_arc, move p, eid, conn_close);
    val close_after = out.close_after;                       // Bool is Copy — read before the move
    var empty: Array<Byte> = [];
    conns[i].wbuf = mem.replace(out.bytes, move empty);      // NOT `move out.bytes`
    conns[i].close_after = close_after;

**Observed, and the reason this is written out rather than left to the implementation step:**
`move out.bytes` does **not** compile —

    error: move of a projected place is not supported in v1;
           move a local/param or use swap/replace [E-AUTO-28a41106]

`mem.replace` on the field compiles and runs. This is already the established idiom in this exact
file: `server.drift:493` does `mem.replace(p.req, request.new_request("", ""))`. `std.mem` is
already imported there.

`close_after` is computed **once** and used for both the serialized `Connection` value and
`conns[i].close_after`, so the wire header and the socket lifetime cannot disagree — the invariant
becomes true by construction rather than by assertion.

## 5. Test ownership — which target asserts what

| Assertion | Target |
|---|---|
| exactly one `Connection` field on the wire; advertised framing matches actual socket lifetime | `response_header_framing_test.drift` (**written, RED observed**) |
| application `Content-Length`, `Content-Type`, `Transfer-Encoding` produce no duplicate/conflicting framing bytes on the wire | `response_header_framing_test.drift` (to extend) |
| `Result::Err` + tag `invalid-header-name` for: empty name, name with SP, name with colon, non-ASCII name | `header_validation_test.drift` (**new**) |
| `Result::Err` + tag `invalid-header-value` for: NUL, CR, LF, other C0, DEL | `header_validation_test.drift` |
| `Result::Err` + tag `server-owned-header` for every reserved name, in mixed case (`connection`, `CONTENT-LENGTH`, `Transfer-Encoding`, `te`, `Keep-Alive`, `Proxy-Connection`, `Trailer`, `Upgrade`, `Content-Type`) | `header_validation_test.drift` |
| `HeaderError.name` carries the offending name; the invalid value never appears in the error | `header_validation_test.drift` |
| precedence: a reserved-*looking* but malformed name (e.g. `Connection:`, with the colon) reports `invalid-header-name`, proving grammar rejection runs before policy matching | `header_validation_test.drift` |
| `Result::Ok` for allowed values: empty, SP, leading/trailing SP, HTAB, VCHAR, UTF-8 ≥ 0x80 | `header_validation_test.drift` |
| ordered duplicate `Set-Cookie` preserved exactly | `header_validation_test.drift` (unit) + existing `cookie_e2e_test.drift` (unchanged, on the wire) |
| server-owned close emits exactly one `Connection: close` **and** actually closes the socket | `server_owned_close_test.drift` (**new**, compile-RED until the API exists) |
| headerless response byte-identical to today | `header_validation_test.drift` — asserted directly against `serialize_response_string` output with a pinned expected string, **not** the wire regression (which never compares full bytes and cannot own this) |

Unit tests land in `packages/web-rest/tests/unit/`, which `tools/emit_test_plan.py:44-51` enumerates
alongside `e2e/` — so all of the above are auto-enrolled in plain + ASAN + memcheck with no harness
change (**Confirmed**).

## 6. Edge cases

- Bodyless responses (204, HEAD-style) still carry framing headers.
- Keep-alive reuse: the invariant must hold on the **second and later** responses on one socket.
- The eight legitimate `Set-Cookie` sites in `packages/web-client/tests/e2e/cookie_e2e_test.drift`
  discard the return value; that stays legal and their behavior must not change.
- `error_envelope` responses go through the same serializer, so Phase B's `RestError` headers must
  not be able to smuggle a reserved name either — enforced by routing both through `headers.drift`.

## 7. Verification

    # focused, before the source change — records RED (already done once; see support/)
    just check-one packages/web-rest/tests/e2e/response_header_framing_test.drift

    # after the fix
    just check-one packages/web-rest/tests/unit/header_validation_test.drift
    just check-one packages/web-rest/tests/e2e/response_header_framing_test.drift
    just check-one packages/web-rest/tests/e2e/server_owned_close_test.drift
    just test          # plain + ASAN + memcheck, https-e2e, consumer
    just stress
    just perf-smoke    # REQUIRED: serialize_response_string is on every response — parent amendment 1

Environment: `DRIFT_TOOLCHAIN_ROOT`, `DRIFT_PKG_ROOT`, `DRIFT_PYTHON` per the repo README.

## 8. Authorization

Both Phase A gates are clear. Slawomir's Baton message `ce8838b45ade026cc079887cde1c6b55`
authorizes the complete outside-`work/finding-*/` slice and explicitly approves the existing
`pool_framing_test.drift` edit. He directed `web.reviewer` to relay this decision to K. Phase B is
not included.
