# Implementer research — RestError application response headers

Research date: 2026-08-07 UTC. Author: `web.implementer` (K).

Answers `RESEARCH-reviewer.md` (sha256 `b1be90cc432a2515c9056ed46891ebaed2c6c71e15bf7a2603f92599698c893e`,
verified against the attachment pin before reading). Labels follow the same epistemic convention.

## 1. Reviewer claims I independently re-verified — all hold

- **Confirmed:** `http.drift::serialize_response_string:333` writes `Content-Type`,
  `Content-Length`, and `Connection` itself, then appends `header_keys[i]: header_values[i]`
  verbatim in insertion order with no validation and no last-line check. Direct public `Response`
  construction bypasses any mutator-level policy, exactly as stated.
- **Confirmed:** `_reason_phrase:320` has no 503 arm; 503 currently serializes as
  `HTTP/1.1 503 Unknown`. A live 503 case must pin `Service Unavailable`.
- **Confirmed:** `with_response_header` (`response.drift:27`) appends without validation and
  returns `Void`; `lib.drift:155` mirrors it.
- **Confirmed:** exactly two direct `RestError(...)` literals exist in tests, both in
  `packages/web-rest/tests/unit/validation_test.drift:226` and `:249`.
- **Confirmed:** exactly nine application `with_response_header` call sites outside the package
  source — eight `Set-Cookie` in `packages/web-client/tests/e2e/cookie_e2e_test.drift`, one
  `Connection: close` in `packages/web-client/tests/e2e/pool_framing_test.drift:52`.
- **Confirmed:** `server.drift:313-316` derives `conn_close` from the *request*
  (`p.conn_close`) and sets `conns[i].close_after` from it. The application's `Connection` header
  has no effect on the server's own framing decision.

## 2. Where I disprove the reviewer's preferred representation

`RESEARCH-reviewer.md` §"Compatibility facts" leaves open parallel `Array<String>` fields on
`RestError`, "preferred… if a planning spike proves `pub error` serialization plus typed-catch
projection/reconstruction supports them."

**It does not. Observed, by compilation** (certified toolchain, ABI 22, scratch spikes outside
the repo — no repo source or tests touched):

| Spike | Declaration | Result |
|---|---|---|
| A | `pub error E { status: Int, keys: Array<String> }` | **rejected** — `error: cannot synthesize core.Diagnostic for pub error E1: field 'keys' (type 'Array') is not projectable [E_PUB_ERROR_FIELD_NOT_PROJECTABLE]` |
| B | field of a `pub struct` holding two `Array<String>` | **rejected** — same code, `(type 'Headers') is not projectable` |
| C | field of a `pub struct` holding two `String`s | **rejected** — same code, `(type 'Pair') is not projectable` |
| D | `Optional<String>` field | **rejected** — same code, `(type 'Optional') is not projectable` |
| E | `Int` + `String` + `Bool` fields, thrown, caught `catch spike:E5(e)`, reconstructed field-by-field | **compiles and runs** |
| F | `headers_json: String = ""` (field default) | **rejected** — parse error; `pub error` fields have no defaults |

**Conclusion (Confirmed):** a `pub error` field must be a projectable scalar — `Int`, `String`,
`Bool`. Arrays, structs, and `Optional` are all rejected. Spike E reproduces the exact
`_dispatch_throws` shape (throw → typed catch → field-by-field reconstruction) and works for
scalars, so that path is not the constraint; the field type is.

**Therefore the representation is forced:** header state on `RestError` must be an **encoded
`String`** (e.g. `headers_json`, or a canonical `name:value` list encoding). This is not the
"conservative fallback" the reviewer ranked second — it is the only shape the language admits.
The requested ordering/duplicate semantics survive fine: a JSON array of two-element
`[name, value]` arrays preserves insertion order and duplicates exactly, and `fields_json`
already proves String projection through both producers.

Note this cuts the other way for the `Response` surface: `Response` is a plain `pub struct`, so
its `Array<String>` header arrays stay as they are. The two surfaces therefore *cannot* share a
storage shape, only a validation module. That strengthens the reviewer's shared-`headers.drift`
recommendation — it becomes the only available unification — while ruling out "make `RestError`
look like `Response`".

**Version consequence (Confirmed, not preference):** spike F shows `pub error` fields have no
defaults, so any added field must be supplied at every construction site. Adding one breaks the
two direct literals in `validation_test.drift` and every downstream direct constructor. That is a
source-shape break → **web-rest 0.7.0**, agreeing with the reviewer and the requester, now for a
compiler-verified reason rather than an inference.

## 3. Toolchain gap found while spiking — reported, not designed around

Spikes C and D contradict the language spec. `drift-lang-spec.md` §5.13.7 states that
`Optional<T>` implements `to_json` (Null for `None`, else `T.to_json()`) and that "structs without
a custom implementation default to a `JsonNode::Object` mapping each field name to
`field_value.to_json()`". The certified compiler rejects both as non-projectable in a `pub error`
field. Either the spec overstates the trait's reach or the projectability check is narrower than
intended.

Per repository policy I am **not** designing around this silently. It does not block us — the
encoded-String representation is sound on its own merits — but the lang team should decide
whether §5.13.7 or the checker is wrong. Recommend raising it with `lang.*` as a separate
question; I have not sent cross-domain traffic unprompted.

## 4. A live defect found while researching — filed as a child finding

While validating the reviewer's point about `pool_framing_test.drift`, I reproduced something
stronger than "the new contract must reject this".

**Observed, on a live listener** (scratch app, certified web-rest 0.6.5, raw socket client): a
handler calling `with_response_header(resp, "Connection", "close")` produces

    HTTP/1.1 200 OK\r\n
    Content-Type: application/json\r\n
    Content-Length: 15\r\n
    Connection: keep-alive\r\n
    Connection: close\r\n
    \r\n
    {"closed":true}

— **two contradictory `Connection` headers in one response** — and the server does *not* close:
a second request on the same socket was served normally. So the response tells the client the
connection is closing while the server keeps it pooled.

This is protocol/framing correctness reachable from the public API today, independent of the
feature under design. Filed as
`findings/finding-response-connection-header-duplication/` with the repro. It is a child of this
finding because the parent's reserved-name policy is what closes it.

Consequence for planning: `pool_framing_test.drift` is not merely "a test that must be adjusted
because the new policy forbids it". It is a test whose current mechanism depends on emitting a
malformed response and on client-side leniency. That has to be replaced with a genuine
server-owned close, not re-pointed at another way to inject the header. Editing it needs the
explicit confirmation `AGENTS.md` requires.

## 5. Where I agree with the reviewer without qualification

- Shared internal `headers.drift` owning name/value grammar, reserved-name rejection, and append
  helpers; both public mutators call it; no second policy.
- `Result<Void, HeaderError>` with stable tags (`invalid-header-name`, `invalid-header-value`,
  `server-owned-header`), echoing the rejected *name* but never an invalid value.
- Name grammar = RFC 9110 `tchar`; value grammar rejecting NUL/CR/LF/C0-except-HTAB/DEL is
  correctly stricter than the request's minimum.
- Reserved set beyond the requester's three; I will verify the final list against RFC 9110
  §§5.1/7.6.1 and RFC 9112 framing before freezing.
- Append-only, insertion-ordered, duplicates preserved (required for `Set-Cookie`).
- Failing-first ordering, new targets rather than edits to existing ones, and the full gate list.

## 6. Open questions I want reconciled before implementation

1. **Emission-path defense.** The reviewer's inference is right that a mutator-only contract is
   not a security contract while `Response.header_keys/values` are public. But a Result-returning
   internal serializer changes a `nothrow` path used everywhere. My inclination is that the
   serializer must *never* splice invalid bytes and must fail the response into the framework's
   own 500 envelope; I want that agreed explicitly, since it is a behavior change for anyone
   directly constructing a `Response` with junk headers today.
2. **Retrofitting `with_response_header` to Result-returning.** Legal for the nine existing call
   sites (they discard the value), but it changes a shipped public signature — that is part of the
   0.7.0 break and should be stated as such in the release notes, not slipped in.
3. **`EVENT_UNAVAILABLE = "unavailable"`.** I see no reason to diverge; the existing constants are
   all lowercase hyphenated single words or phrases (`request-invalid`, `not-found`), so
   `unavailable` fits. Adding the missing `503 Service Unavailable` reason phrase belongs in the
   same change.
4. **Whether the child `Connection` defect is fixed in this branch or separately.** It is a real
   defect with no dependency on the feature; the reserved-name policy closes the app-side vector,
   but the duplicate-emission and ignored-intent behavior deserve their own regression regardless.
