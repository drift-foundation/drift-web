# PLAN — finding-rest-error-headers (formal reviewer plan)

Owner: `web.reviewer`. Status: **formally cleared with named conditions on 2026-08-11.** This
supersedes the earlier reconciled plan and is the only formal implementation plan. Phase A remains
first; Phase B is not eligible until the child is independently reviewed and closed.

**Authorization boundary (Slawomir, relayed 2026-08-07):** `work/finding-*/` is free-range — plans,
repros, supportive tests, research. **Everything outside it — new tests, existing tests, and product
source under `packages/**` — requires his explicit GO per implementation slice.** Phase A received
that GO through Baton on 2026-08-11, including the existing `pool_framing_test.drift` edit. Phase B
and its `validation_test.drift` fixture edits remain separately gated.

Built from `PLAN-DRAFT-reviewer.md` (sha256
`f94c103821912b2f0e9f47d19f0f4f56ae308c0b5b4da4fd9e5cbbc65fbfe659`, pin verified before reading),
`RESEARCH-reviewer.md`, and `RESEARCH-implementer.md`. Child-first sequencing is the reviewer's
proposal and I accept it: protocol/framing correctness is pinned and fixed before the feature.

## 0. Fresh protocol-10 clearance (2026-08-11)

- `web.implementer` independently re-read the current tree and reran every load-bearing spike:
  **clear with conditions**. One missing downstream case was found and accepted below: web-rest
  currently serializes DriftQuery's live 422 response as `422 Unknown`, so Phase B also adds the
  RFC 9110 reason phrase `422 Unprocessable Content` and pins it on the status line.
- `dq.reviewer` independently re-read the downstream request and Slice 19 contract: **clear with
  named conditions**. Those conditions are atomic validation, exact returned/thrown 503 wire
  assertions, no DQ-specific test wedge in web-rest, child-first execution, complete verification,
  and a certified directed handoff before DQ implementation begins.
- `web.reviewer` independently confirmed the current web serializer, the live DQ 422 call site,
  the Slice 19 mapping/test row, and RFC 9110 §15.5.21. No other plan shape changed.
- Slawomir approved Phase A through Baton message `ce8838b45ade026cc079887cde1c6b55`, explicitly
  including the existing `pool_framing_test.drift` edit, and directed `web.reviewer` to relay his
  decisions to the implementer. Phase A is authorized; Phase B remains separately gated.

## 1. Settled by both research passes

- Parent is a cross-team feature request; the child is a `CORE_BUG`.
- `RestError` header storage must be a required `headers_json: String`. Arrays, wrapper structs,
  and `Optional` are not `pub error`-projectable — **Observed** on both toolchain lanes, matrix in
  `repro/projectability-matrix/`.
- web-rest **0.7.0**.
- One `headers.drift` validation policy serving both the `Response` and `RestError` mutators.
- Public mutators return `Result<Void, HeaderError>` with stable tags; names are RFC `tchar`;
  values reject C0 except HTAB, plus DEL; reserved names rejected ASCII case-insensitively;
  insertion order and duplicates preserved.
- `EVENT_UNAVAILABLE = "unavailable"`; reason phrases `422 Unprocessable Content` and
  `503 Service Unavailable`.
- `pool_framing_test`'s current behavior is not a contract — it depends on the child defect.

## 2. Emission-path defense (reviewer's design, now verified)

Adopt the reviewer's representation-boundary approach rather than spreading Result-returning
changes across the hot path:

1. `Response.status` and `Response.body` stay public; the header arrays become module-private.
2. Read-only accessors for `web.rest.http`.
3. All application appends go through Result-returning `with_response_header`, backed by
   `headers.drift`.
4. A private `close_connection: Bool` (default false) plus a server-owned public mutator and
   internal read accessor.
5. `server.drift` computes `close_after = request_conn_close || response_close_connection`,
   serializes exactly one server-owned `Connection`, and applies the same boolean to socket
   lifetime.

**I verified the load-bearing language assumption rather than accepting it** (spikes, certified
0.35.0+abi22, scratch modules outside the repo):

- An accessor `pub fn header_key(r: &Resp, i: Int) nothrow -> &String { return &r.keys[i]; }`
  across a module boundary **compiles and runs**. The escape rule is satisfied, and no per-header
  copy is needed — so this costs no extra allocation on the response path.
- Negative control 1: a foreign module reading `r.keys` is **rejected** — `error: field 'keys' is
  private [E-PRIVATE-FIELD]`.
- Negative control 2: a foreign module *constructing* `Resp(status = …, keys = …)` is **rejected**
  with the same diagnostic.

Negative control 2 is the one that matters: it is what actually closes the bypass. Without it,
"private" could have been decorative and directly constructed responses would still splice
unvalidated bytes.

**Confirmed** fallout check: no doc, example, or test anywhere in the tree references
`header_keys`/`header_values`, and `Response(...)` literals exist only at `response.drift:24` and
`:73`. So this break has zero in-tree consumers to migrate.

`RestError` stays publicly constructible, since `pub error` requires projectable fields. Its
`headers_json` decoder in `error_envelope` validates the whole encoded list defensively: malformed
JSON, wrong shapes, unequal or missing pair elements, and any invalid or reserved name fail into a
safe standard 500 envelope carrying the current `event_id` and no application headers. Raw bytes
are never spliced. `with_error_header` remains the observable rejection path.

`with_error_header` validates the **new** pair before examining or rebuilding prior encoded state.
An invalid new pair returns the observable `HeaderError` and leaves `headers_json` byte-for-byte
unchanged. Only a valid new pair may trigger the documented rebuild-from-empty behavior for invalid
prior state.

## 3. Phase A — activate and close the child `CORE_BUG`

Detail lives in `findings/finding-response-connection-header-duplication/PLAN.md`.

1. **Regression first, observed RED:** new `packages/web-rest/tests/e2e/response_header_framing_test.drift`
   (reviewer's name; supersedes my `connection_header_test.drift`). Calls the current public setter
   as a discarded call so the source stays valid across the signature change. A raw client asserts
   that an application attempt to set `Connection` yields exactly one server-owned header, and that
   advertised lifetime matches actual socket lifetime. Must fail on 0.6.5 with two contradictory
   fields and socket survival.
2. Boundary cases in the same target for application `Content-Length` and `Transfer-Encoding`.
3. Add `headers.drift`, `HeaderError`, private `Response` header storage plus read accessors,
   Result-returning `with_response_header`, the explicit response-close flag and API, and server
   propagation of the close decision.
4. Positive server-owned close case: exactly one `Connection: close` and EOF after the response.
5. **With explicit user approval**, rework `pool_framing_test.drift` onto the supported close API,
   preserving its client-pool assertions. See §6.2 — this step is not optional.
6. Focused target, then full `just test` (plain + ASAN + memcheck, https-e2e, consumer),
   **plus `just stress` and `just perf-smoke`** — see §6.1. Then child review. Close the child only
   with both the pinned regression and the root fix present.

## 4. Phase B — parent `RestError` feature, only after the child closes

1. **Public-API/live regression first, observed RED:** `packages/web-rest/tests/unit/error_headers_test.drift`
   and `packages/web-rest/tests/e2e/rest_error_headers_test.drift` before source support; record the
   missing-API compile failure.
2. Required canonical `headers_json: String`, initialized to `"[]"` **at every construction site**
   (`rest_error`, all six typed-event conversions, and the `_dispatch_throws` reconstruction) — see
   §6.3. Encoding is an ordered JSON array of two-element `[name, value]` arrays, so duplicates and
   order survive.
3. Result-returning `with_error_header`, sharing `HeaderError` and the validation module.
4. Decode and validate in `error_envelope`, copying validated pairs into the private `Response`
   storage (same module, so the accessors are not needed there). Headerless envelope bytes and
   behavior preserved exactly.
5. Copy `headers_json` through the caught `RestError` in `_dispatch_throws`; typed REST event
   conversions initialize headerless.
6. Add and export `EVENT_UNAVAILABLE`; add the `422 Unprocessable Content` and
   `503 Service Unavailable` reason phrases.
7. `tests/consumer/rest_error_headers_test.drift`, registered in the consumer plan. Covers
   facade-only setter error matching, returned-error live 503 + `Retry-After`, thrown-error
   preservation, standard envelope parity, ordered duplicates, invalid names/values/reserved names,
   malformed direct `RestError` construction failing safely, and an invalid new pair leaving prior
   encoded state unchanged. Live returned/thrown 503 cases assert the exact status line, exactly one
   `Retry-After` with the expected value, the standard envelope, and no framing duplication. The
   web-rest suite also pins the exact 422 status line.
8. **With explicit user approval**, update the two defensive `RestError(...)` fixtures at
   `validation_test.drift:226,249` for the required new field.
9. Docs and 0.7 break notes; manifest to 0.7.0; reseal web-rest; `just test`, `just stress`,
   `just perf-smoke`, `just trust-check`.

Web-rest proves its own public returned/thrown routes. Do **not** add a DQ-specific executor wedge,
serve flag, or downstream-only test seam to web-rest; DriftQuery owns its later deterministic live
503 seam.

## 5. Non-blocking toolchain question

The spec/compiler disagreement about `Optional` and struct `Diagnostic` projectability is
documented evidence for the lang team. It does not delay this plan and does not make `headers_json`
a workaround — an ordered encoded list is a sound public error carrier on its own merits. Agreed
with the reviewer. It should be recorded as an open lang-team question rather than as a settled
language constraint, since spec §5.13.7 says otherwise.

## 6. My three amendments to the reviewer draft

### 6.1 Phase A must run `stress` and `perf-smoke`, not only `test`

The draft's Phase A step 6 lists plain/ASAN/memcheck via `just test`. But Phase A modifies
`serialize_response_string`, which runs on **every response**, and adds an accessor indirection per
header. This repository has already been bitten once by exactly this class: the 0.33.88
`framework_cost` failure traced to a per-release `getenv` in the string path. A hot-path change
cannot be assumed perf-neutral on the strength of a correctness gate. Phase A gets the same
`just stress` + `just perf-smoke` treatment Phase B already has.

### 6.2 Withholding approval for the `pool_framing_test` rework is not a safe default

The draft treats step A5 as gated on user approval, which is correct. But the failure mode if
approval is withheld deserves stating plainly, because it is counterintuitive: after step A3 the
mutator rejects `Connection`, so `_close_handler` appends nothing, the response says `keep-alive`,
the client keeps the connection pooled, and `scenario_server_close`'s three assertions — status,
body, and "third request succeeds" — **all still pass**. The test does not go red. It goes
*vacuous*: it claims to prove client pool eviction while exercising nothing of the kind.

So the choice is not "rework it or leave it". It is "rework it, or knowingly ship a test that
passes without testing its stated behavior". If approval is not forthcoming, Phase A must not
proceed past step A3.

### 6.3 `headers_json: String = "[]"` is not expressible as written

Draft step B2 reads "required canonical `headers_json: String = "[]"` initialization"; the same
line correctly notes no field default is possible. Spike F confirmed the parser rejects a default
on a `pub error` field outright. Restating it in the plan as *initialization at every construction
site* removes the risk that someone later reads that line as a declaration default and writes code
that cannot compile. Substantively we agree; this is wording that has to survive being read months
from now.

## 7. Authorization gate

Repository policy requires Slawomir's explicit confirmation before editing existing tests. Required
existing-test edits are exactly:

- `packages/web-client/tests/e2e/pool_framing_test.drift` — replace the malformed custom
  `Connection` injection with the server-owned close API.
- `packages/web-rest/tests/unit/validation_test.drift` — add the required `headers_json` field to
  the two defensive direct-construction fixtures at `:226` and `:249`.

The formal plan and §6 amendments are acknowledged. Slawomir authorized Phase A through Baton
message `ce8838b45ade026cc079887cde1c6b55`, explicitly including the
`pool_framing_test.drift` rework, and directed `web.reviewer` to relay decisions to K. Phase B's
`validation_test.drift` edit remains gated on later Phase B authorization after the child closes.
