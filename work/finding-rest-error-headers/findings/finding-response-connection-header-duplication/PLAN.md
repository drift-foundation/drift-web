# PLAN — finding-response-connection-header-duplication

Status: **Phase A authorized 2026-08-11; ready for implementation.** The joint plan is frozen and the executable
detail is in `EXECUTION.md` (affected-file list, signatures, patch shapes, edge cases, verification
commands).

**Authorization boundary (Slawomir, relayed 2026-08-07):** anything inside `work/finding-*/` is
free-range — plans, repros, supportive tests, research. **Anything outside it — new tests, existing
tests, and product source under `packages/**` — requires his explicit GO for the implementation
slice.** Slawomir supplied that GO through Baton message `ce8838b45ade026cc079887cde1c6b55`,
explicitly including the existing `pool_framing_test.drift` edit, and directed `web.reviewer` to
relay decisions to the implementer. One artifact was created before the earlier boundary correction
and is preserved untouched: see `PROGRESS.md` and `support/`.

Sequencing, agreed on the Baton thread `web-rest-error-headers`: the parent feature stays paused,
and the first change on GO is the already-written failing regression, whose RED is already recorded.

Everything below is **Proposed** unless labelled otherwise. The implementer revalidates against the
tree when work starts.

## 1. The invariant to pin

Stated so it survives the parent's API change:

> A response carries **exactly one** `Connection` header, and its value agrees with what the server
> actually does with the socket.

Today both halves fail together: an application-set `Connection: close` yields two headers
(`keep-alive` then `close`), and the socket stays open and serves the next request. See
`FINDING.md` for the reproduced wire bytes; `repro/run.sh` re-runs it.

Framing this as one invariant rather than two assertions matters, because after the fix nothing is
advertised at all on this path (the mutator rejects the name), so a bare "must say close" assertion
would be wrong. "One header, and it tells the truth" is correct before and after.

## 2. Proposed failing-first regression

**Confirmed** (mechanism): `tools/emit_test_plan.py:154-168` enumerates every `*.drift` under the
test roots and emits `#plain`, `#asan`, and `#run-memcheck` jobs per file. So a new file dropped in
`packages/web-rest/tests/e2e/` is automatically covered by ASAN + memcheck, satisfying the standing
repository rule with no harness change. `serve_test.drift` is the precedent for a raw-socket e2e
test using `std.net` directly.

Target: `packages/web-rest/tests/e2e/response_header_framing_test.drift` — **already written**, RED
already observed. Byte-identical copy and full output pinned in `support/`.

- Route whose handler calls today's `with_response_header(resp, "Connection", "close")`.
- Raw socket request; parse the status line and header block.
- Assert **exactly one** `Connection` header.
- Then send a second request on the same socket and assert the outcome **agrees** with the
  advertised value: `keep-alive` → served; `close` → not served.

RED today on the first assertion (two headers), and independently on the agreement check. GREEN
after the fix, when the mutator refuses the name and the server's own `keep-alive` is both the only
`Connection` header and the truth.

Deliberately no dependency on new API, so this test is RED **behaviorally** rather than by compile
error, and stays meaningful across the parent's 0.7.0 signature change (the nine existing call
sites already discard the mutator's return value, so ignoring a new `Result` still compiles).

Second target, for the replacement facility (compile-RED until the API exists), covering: a
server-owned close both emits a single `Connection: close` **and** actually closes the socket.

Also worth covering in the same file, **Inferred** from the same code path and not yet reproduced:
`Content-Length` and `Transfer-Encoding` supplied by an application. Those are the smuggling /
response-splitting cases; the same verbatim-append path produces them.

## 3. Root fix — options and recommendation

**Confirmed** root cause: `http.drift:333` writes server-owned `Content-Type`, `Content-Length`,
`Connection`, then appends every `header_keys[i]/header_values[i]` verbatim with no reserved-name
filter and no post-assembly check; `server.drift:313-316` derives `conn_close` and
`conns[i].close_after` from the request only, so no response header can influence framing.

**AGREED SHAPE: option D — encapsulation.** The exact patch shape is in `EXECUTION.md`; this
section records the decision and why the alternatives lost.

D removes the bypass at the representation boundary instead of validating twice: `Response`'s header
arrays and the new close flag become module-private, `web.rest.http` reads them through borrowed
accessors, and every application write goes through the validating Result-returning mutator. A
directly constructed `Response` can no longer exist outside `web.rest.response`, so the serializer
only ever receives module-produced header state.

| Option | Why not |
|---|---|
| A — reserved names rejected in the shared validation module only | Necessary but **not sufficient**: with public header arrays, a directly constructed `Response` still splices anything. |
| B — A + silent defensive filter at emission | Closes the hole, but silent dropping contradicts the observable-failure principle the requester and reviewer both set. |
| C — A + fail-closed serializer returning `Result` | Consistent with that principle, but makes an every-response `nothrow` path fallible. Superseded by D, which needs neither. |

**Why D is closed rather than advisory (Observed, certified 0.35.0+abi22):** a foreign module is
rejected both *reading* a private field and *constructing* the struct — `error: field 'keys' is
private [E-PRIVATE-FIELD]` — while an accessor returning `&String` derived from `&Resp` compiles,
runs, and copies nothing. The construction control is the decisive one; without it D would collapse
back to C. Evidence in the parent `PLAN.md` §2 and `PROGRESS.md`.

Separately from encapsulation: a **server-owned close facility**, so an application can request
connection close through a supported API that also drives `close_after`, instead of writing a header
that today does nothing.

**Confirmed compatibility fact:** `Response(...)` literals are constructed in exactly two places in
the whole tree, both inside `packages/web-rest/src/response.drift` (`:24`, `:73`). No test, example,
or other package constructs one directly. So adding a field to `Response` is source-compatible for
every in-tree caller. It remains a public-struct shape change for downstream direct constructors —
which is acceptable only because the parent already forces web-rest 0.7.0. If the parent's
representation decision were ever to change such that 0.7.0 is not needed, this facility would have
to be re-costed.

## 4. Edge cases the plan must not miss

- Case-insensitive matching: `connection`, `CONNECTION`, `Connection` must all be reserved
  (ASCII case-insensitive, per the parent's grammar decision).
- HEAD/204 and other bodyless responses — the framing headers still apply.
- The error path: `error_envelope` responses go through the same serializer, so the parent's new
  `RestError` headers must not be able to smuggle a reserved name either.
- Keep-alive reuse: the invariant must hold on the second and later responses on one socket, not
  just the first.
- No behavior change for the eight legitimate `Set-Cookie` call sites.

## 5. Existing-test interaction — a gate, not a detail

`packages/web-client/tests/e2e/pool_framing_test.drift:52` (`_close_handler`) is the only in-tree
consumer of the defective behavior. Its `scenario_server_close` proves client pool eviction by
sending a malformed response and relying on client leniency — it encodes the defect as the
contract. It must be rewritten onto the server-owned close facility, or onto a narrow raw-server
fixture, so it still tests client pool behavior without granting applications framing control.

`AGENTS.md` requires explicit confirmation before editing an existing test, and forbids bending
tests around defects. Slawomir approved this specific edit through Baton message
`ce8838b45ade026cc079887cde1c6b55` and explicitly made `web.reviewer` the decision relay to the
implementer. The gate is clear for this Phase A slice.

## 6. Refactor-trigger check

**Confirmed:** this repository has no refactor-trigger registry — `docs/` and `tools/` contain none,
and the only occurrences of the term are `AGENTS.md`'s generic instruction and the reviewer's own
research file. (`refactor_triggers.md` in the toolchain doc tree belongs to the compiler project,
not to drift-web.) No trigger entry applies.

## 7. Verification

- Focused: `just check-one packages/web-rest/tests/e2e/response_header_framing_test.drift`, run
  **before** the source change to record RED. Already done once — output pinned in `support/`.
- Full `just test` (plain + ASAN + memcheck, https-e2e, consumer).
- `just stress`.
- `just perf-smoke` — the serializer is on every response, so a filter or fail-closed check there is
  a hot-path change and must be re-sampled, not assumed neutral.
- Version/reseal for web-rest 0.7.0 then `just trust-check`, coordinated with the parent.

## 8. Completion criteria

Per `AGENTS.md`, both required: a **pinned in-tree regression** and a **root-cause fix**. The
parent's reserved-name policy alone is a partial resolution — it does not cover directly
constructed `Response` values or the missing server-owned close — and must not be recorded as
closing this finding.
