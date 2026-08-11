# PROGRESS — finding-response-connection-header-duplication

Owner: implementer (`web.implementer`, actor `k`). Single writer.

## Current state (top of file; history below is append-only)

**Phase A authorized and implemented; adoption verification in progress.** The slice exists in the
working tree as an **unattributed candidate** — see the 2026-08-11T06:1xZ entry, which is the one
that matters now. Both gates that blocked this finding are cleared: Slawomir approved Phase A and
the `pool_framing_test.drift` edit through Baton (`ce8838b45ade026cc079887cde1c6b55`, quoted in
`review-2026-08-11T04-52-30Z.md`), and `web.reviewer` authorized adoption-by-re-derivation
(`fe3025ca4b5eb155eda88c1fe18d9999`).

Executable detail in `EXECUTION.md` (Phase A only); Phase B lives in the parent's `EXECUTION.md`
and is untouched.

**SIGNED OFF by `web.reviewer` 2026-08-11T13:12:49Z** (message
`c494262fabd67e7cf1fa55cc961627bc`; acknowledged in `1a8cea40f1a93dc438a2762d6012efb8`). No Phase A
changes requested. The `CORE_BUG` completion contract is met and this child is closed on the
implementer side.

Reviewer's final rulings: removing the three `TAG_*` constants is the plan-conformant result (the
earlier review's acceptance was "permissive, not a requirement to retain"); the one-line manifest
enrollment is a necessary Phase A integration exception; the refreshed 0.6.5 claim is an accepted
development gate prerequisite, distinct from the deferred 0.7 bump and reseal; headerless byte parity
correctly lives in the raw-socket e2e rather than a unit test importing a private serializer; and
Phase B's untouched error-header API does not keep this child open, since no error-header
application vector exists yet.

The sign-off is journaled by its author as `review-2026-08-11T13-12-28Z.md` in this folder, so the
folder stands alone as the record. (I first claimed it was missing and asked the reviewer to write
it; that was false — the file predates my message by ~40 seconds and I asserted it from the Baton
message instead of looking. Withdrawn in `fd44be64dfd50391986c1976da9a0dad`.)

**Not closed out as a folder:** nothing is committed. Folder deletion happens after the branch
merges, per `AGENTS.md`.

**Phase B is NOT started and this sign-off does not authorize it.**

Verified by me on this tree: the candidate diff re-read against `PLAN.md`; the child's RED
independently re-derived on a pre-fix tree; both new socket tests read assertion by assertion; two
real test defects found and closed; the unauthorized exports removed; the author claim refreshed via
the repository ceremony; `just test`, `just stress` and `just perf-smoke` all PASS.

The child's completion criteria are both met: a pinned regression in the tree proper, and a root-cause
fix. Not closed — closure waits on the reviewer's pass over the current bytes.

---

Historical entries follow.

State at filing: **filed and queued.** No implementation. No source or test changes.

## 2026-08-11T06:1xZ — Phase A candidate adopted by re-derivation; attribution gap recorded

### The attribution gap, stated plainly

Between **04:56Z and 06:00Z** a complete Phase A implementation appeared in the working tree. My
last entry before it (parent `PROGRESS.md`, 04:47Z) states that nothing outside `work/finding-*/`
had been touched, and no entry in either folder records the change. **I have no live-turn
attestation for authoring any of it, and neither does `web.reviewer`**, which stated
(`fe3025ca4b5eb155eda88c1fe18d9999`) that the diff was already present when its session first
inspected the tree and that the record does not prove who wrote it. `work/` is untracked and
nothing is committed, so no history can settle it.

It is therefore adopted as an **unattributed candidate**: nothing below is believed because the
code looks finished or because someone said it works. Each claim is one I re-derived.

`web.reviewer` also disclosed that while running under a wrong participant identity it made
temporary edits to the two new socket tests and to both implementer-owned `PROGRESS.md` files, then
reverted them "to their exact pre-correction line counts". Line-count parity is not byte parity,
and with `work/` untracked nothing can check it — so both socket tests were read assertion by
assertion against `PLAN.md` rather than trusted, and this file is being rewritten by its owner
anyway.

### What the candidate contains

`headers.drift` (new, one shared validation policy); `Response` header arrays and close flag made
private with borrowed read accessors; `with_response_header` returning
`core.Result<Void, HeaderError>`; `close_response_connection` as the supported close path;
`DispatchOut` carrying serialized bytes and the single close decision together; `http.drift` reading
headers through the owning module's accessors; `pool_framing_test.drift` moved onto the owned API.
Three new tests. Phase A scope only — no 422, no `with_error_header`, no Phase B bleed.

### RED re-derived independently — the evidence this finding turns on

A RED I did not observe myself is not evidence I can hand off. Reproduced without mutating the repo
or touching Git: the tree was copied to a scratch directory, product sources restored to their `HEAD`
bytes with `git show`, `headers.drift` removed, and the regression run there.

```
phase 'build' (1 jobs)
  ok    response_header_framing_test (22.3s, exit=0)
phase 'run' (1 jobs)
  FAIL  response_header_framing_test#run (0.0s, exit=7)
      FAIL: expected exactly 1 Connection header, saw 2
            header block was:
      HTTP/1.1 200 OK
      Content-Type: application/json
      Content-Length: 15
      Connection: keep-alive
      Connection: close
```

It **builds** on the pre-fix tree and fails at run time, which is what `PLAN.md` §1 required: a
behavioral RED, not a compile error, so it stays meaningful across the 0.7.0 signature change. The
same file is GREEN on the candidate tree. The other two new tests cannot be RED this way — they
exercise API that does not exist pre-fix — which is expected and is why this file carries the
invariant.

### Focused runs on the current tree (certified toolchain)

| test | build | run |
| --- | --- | --- |
| `tests/unit/header_validation_test.drift` | ok 21.0s | ok |
| `tests/e2e/response_header_framing_test.drift` | ok 22.2s | ok |
| `tests/e2e/server_owned_close_test.drift` | ok 21.9s | ok |
| `web-client tests/e2e/pool_framing_test.drift` | ok 27.4s | ok |
| `web-client tests/e2e/cookie_e2e_test.drift` | ok 27.8s | ok |

`cookie_e2e_test.drift` is included deliberately: its eight handlers discard the now-`Result`
return, which had to be confirmed still legal rather than assumed.

### Assertion review of the two tests the reviewer had touched

Both pin what `PLAN.md` calls for, and nothing else:

- `response_header_framing_test.drift` — exactly one `Connection` field; the advertised framing
  matches the socket's real behavior in both directions (advertised close must not serve again;
  advertised keep-alive must); exactly one `Content-Length` and one `Content-Type`; zero
  application `Transfer-Encoding`; the server's own `Content-Length` not overwritten by the
  application's bogus `999`; full-byte parity for a headerless response; and ordered duplicate
  `Set-Cookie` preserved with a rejected `Connection` leaving the accepted headers undisturbed.
- `server_owned_close_test.drift` — one `Connection: close`, the socket actually closing, plus a
  keep-alive control proving reuse still works.

### The author-claim: I was wrong, and the gate caught it

I read `EXECUTION.md:37-38` ("The 0.7.0 version bump and reseal happen once, after Phase B") as
putting the 05:08:29Z author-claim re-mint out of Phase A scope, and reverted the claim to its
committed `HEAD` bytes. That broke `just test`:

```
error: author claim at drift/web-rest.author-claim binds source_content_id
'sha256:f5058556…', but this build's source hashed to 'sha256:f2ba87b6…'.
```

`consumer-check` deploys the packages, and deploy requires the claim to bind the *current* source
bytes. So a source change in Phase A forces a re-mint whether or not a version moves — the plan line
governs the **version bump and reseal**, not the dev-loop claim refresh. It also costs nothing here:
0.6.5 is the uncommitted working version from the 0.35.0 adoption, not a certified release, so
re-minting it restamps nothing that was ever published.

Re-minted with the repository's own ceremony, `just author-claim web-rest`, rather than by restoring
the bytes I had overwritten:

```
version:           0.6.5
source_content_id: sha256:f2ba87b6cd5256910af4c5087f89b0a5bb974aa8dea9762322ca46980444a8f2
release_utc:       2026-08-11T06:27:31Z
```

The unattributed candidate had this right and I broke it; recording that rather than quietly
restoring it. The 0.7.0 bump stays deferred to the single release step after Phase B, as planned.

**Plan defect, raised not patched:** the same lines say Phase A does not touch `drift/manifest.json`.
That cannot hold — `headers.drift` is a new module, and an unlisted module does not build, so the
module-list entry is unavoidable in Phase A. The manifest change in the tree is exactly that one
line, with the version left at `0.6.5`, which is the only self-consistent reading. Flagged for the
reviewer rather than edited under review.

### Gates — all three on the byte-identical final tree

Re-run after the author-claim correction so every number comes from one tree state rather than two.

Numbers below are the FINAL run — after the two test defects in the 07:0xZ entry AND the export
removal in the 07:1xZ entry. Two earlier all-green runs exist (`framework=0.60/rest=1.46` before the
test fixes, `0.62/1.51` before the export removal); both are superseded and neither is the one to
cite. The author claim was refreshed again for this run, since source changed:
`source_content_id: sha256:0b9ae053010114332161d6b456f53e1f32225d68858e4f565002805998dd4b7c`,
`release_utc: 2026-08-11T07:15:19Z`, version still 0.6.5.

| gate | result |
| --- | --- |
| `just test` | **PASS** — 190 unit/e2e jobs ok (plain + ASAN + memcheck), then 30 consumer jobs ok (plain + memcheck), plus https-e2e |
| `just stress` | **PASS** — scenario A (REST concurrency) ∥ B→C (TLS contamination → pool stale), then B+C under memcheck |
| `just perf-smoke` | **PASS** — `drift_framework_ratio=0.62` (baseline 0.65), `drift_rest_ratio=1.55`, `drift_raw_ratio=0.94` |

Every new test ran in all three lanes, which is the standing cert rule for new tests:

```
web-rest-unit-header_validation_test#run-plain / #run-asan / #run-memcheck        ok
web-rest-e2e-response_header_framing_test#run-plain / #run-asan / #run-memcheck   ok
web-rest-e2e-server_owned_close_test#run-plain / #run-asan / #run-memcheck        ok
web-client-e2e-pool_framing_test#run-plain / #run-asan / #run-memcheck            ok
web-client-e2e-cookie_e2e_test#run-plain / #run-asan / #run-memcheck              ok
```

`pool_framing_test` and `cookie_e2e_test` are listed because they are the behavior most at risk from
this slice: the first was reworked onto the owned close API, and the second is the eight-handler
proof that discarding the new `Result` return still works.

Perf note: `drift_raw_ratio` reads 0.94 here against 1.00 in the pre-correction run. That is the Go
raw-TCP reference moving (294k → 312k req/s between samples), not the Drift side — `rest` and
`framework` are unchanged at 1.46 and 0.60, and this slice touches no raw-TCP path.

## 2026-08-11T07:0xZ — two real test defects closed, re-derived from the acceptance criteria

`web.reviewer` disclosed the exact temporary edits it had made under the wrong identity and named two
concerns. Both are real, and both are mine to have missed. Re-derived from `PLAN.md` §1 and the
current tree rather than copied from its patch.

### 1. The reader could not have been trusted for what it was asserting

`_read_response` returned as soon as the accumulated bytes CONTAINED `\r\n\r\n`, so it could return
with the body still unread in the socket. Both e2e files then read several responses from one
kept-alive socket, and `response_header_framing_test.drift` asserts full-byte equality against
strings that include the body. It passed only because the server writes each response in one write
and the reader happened to get it whole — timing, not contract. A body left behind would prepend
itself to the next response and fail a parity assertion for a reason having nothing to do with
headers.

That is a latent flake in the file that is the regression pin for a framing bug, which is the worst
possible place for one. Both files now read exactly one complete message: header block, then
precisely `Content-Length` bytes, via a new `_content_length` helper that parses the declared length
out of the header block.

### 2. The bodyless case was missing, and it is the sharpest one

Added `/empty` — a 204 with no body whose handler also attempts `Connection`, `Content-Length: 17`
and `Transfer-Encoding: chunked`. It is asserted as the THIRD message on the same kept-alive socket,
which doubles as proof that the reader consumed the two previous bodies.

**Isolated and confirmed load-bearing.** A probe containing only the bodyless exchange was run on
both scratch trees:

- fixed tree — **passes**
- pre-fix tree — **fails (exit 22)**, and the pre-fix wire shows exactly what the assertion is for:

```
  Content-Length: 17
  Transfer-Encoding: chunked
expected: HTTP/1.1 204 No Content
          Content-Type: application/json
          Content-Length: 0
          Connection: keep-alive
```

A bodyless response with a bogus `Content-Length` and a `Transfer-Encoding` is the
request-smuggling/response-splitting shape, and there is no body to contradict it.

**A false start worth recording**, because it nearly went into a handoff as evidence: my first two
probes were generated through an unquoted shell heredoc, which collapsed `\r\n` in the request
literal into real newlines. The server never saw a complete request, so every read timed out and the
probe "failed" identically on both trees — including for a known-good route. I caught it by checking
that the unmodified test passes in the same copied tree, then inspecting the generated bytes. The
probe was measuring my generator, not the server. Only the corrected probe above is evidence.

## 2026-08-11T07:1xZ — reviewer rulings applied; unauthorized public surface removed

`web.reviewer` accepted both corrections I had raised and returned two further pre-handoff findings.

**Accepted rulings, now settled.** The one-line `headers.drift` enrollment in `drift/manifest.json`
is a necessary Phase A integration change — child `EXECUTION.md:37` is factually wrong and the plan
stays unedited, with the disproving evidence here and the exception to be formalized in the review
pass. The refreshed 0.6.5 development claim is accepted as a gate prerequisite, distinct from the
deferred 0.7 bump and final reseal.

**Unauthorized public surface removed.** `TAG_INVALID_HEADER_NAME`, `TAG_INVALID_HEADER_VALUE` and
`TAG_SERVER_OWNED_HEADER` were public constants in both `headers.drift` and `lib.drift`. Verified
against the plan rather than taken on trust: the pinned facade in child `EXECUTION.md` is exactly
`pub type HeaderError`, `with_response_header` and `close_response_connection`, and the plan names
tag values as literals (`:84`, `:210`, `:214`). Three public symbols nobody authorized, in the slice
whose purpose is narrowing the public surface. Removed from the facade entirely and demoted to
module-private in `headers.drift`, where the errors carrying them are produced.

`header_validation_test.drift` now pins the literal strings `"invalid-header-name"`,
`"invalid-header-value"`, `"server-owned-header"`. That is the stronger assertion regardless of the
API question: a test comparing a constant against itself passes even if the value an application
receives changes.

**Single-SP boundary added.** The value matrix names SP separately from leading/trailing SP. A value
of exactly one space is where an implementation that trimmed before checking emptiness would call it
empty, and one that rejected SP outright would reject it; `"  padded  "` exercises neither. Now
covered explicitly.

## 2026-08-07 — filed

Discovered while researching the parent finding. Reproduced on a live listener with certified
web-rest 0.6.5: an application-set `Connection: close` yields two contradictory `Connection`
headers on the wire, and the server continues serving the socket it just told the client it was
closing. Root cause confirmed in `http.drift:333` (verbatim append after server-owned headers,
no reserved-name filter) and `server.drift:313-316` (`conn_close`/`close_after` derived from the
request only).

Repro committed to `repro/` as a scratch app plus `run.sh`; nothing in `packages/**` was touched.

Classified `CORE_BUG` per `AGENTS.md` (protocol/framing correctness). Stop-and-confirm gate
satisfied by reporting it on the Baton thread `web-rest-error-headers` to `web.reviewer` at
filing time, with minimal repro, root cause, and suspected subsystem.

## 2026-08-07T14:50Z — planning evidence completed

`web.reviewer` acknowledged the `CORE_BUG` classification, paused parent feature implementation,
notified Slawomir, and asked for the child's planning evidence to be finished. `PLAN.md` is now
implementation-ready:

- The invariant to pin, phrased to survive the parent's API change: exactly one `Connection`
  header, and its value agrees with what the server actually does with the socket.
- A proposed regression that is RED **behaviorally** today rather than by compile error, so it
  stays meaningful across the 0.7.0 signature change. **Confirmed** that a new file under
  `packages/web-rest/tests/e2e/` is auto-enrolled in plain + ASAN + memcheck by
  `tools/emit_test_plan.py:154-168`, so the standing ASAN/memcheck rule needs no harness change.
- Three root-fix options with a recommendation (fail-closed at the emission point), flagged as
  needing parent-level agreement because the parent owns the observable-failure contract.
- **Confirmed** compatibility fact for the server-owned close facility: `Response(...)` literals
  exist in exactly two places tree-wide, both inside `response.drift` (`:24`, `:73`). Adding a
  field is source-compatible for every in-tree caller, and is acceptable downstream only because
  the parent already forces 0.7.0.
- **Confirmed** no refactor-trigger registry exists in this repository, so no trigger entry applies.

Agreed with the reviewer's sequencing: after plan agreement, the first implementation change is
this regression, observed RED before the root fix.

Still blocked on the `AGENTS.md` gate for editing `pool_framing_test.drift` — not requested, not
given.

## 2026-08-07T15:0xZ — Phase A step 1 done: regression added, RED observed

Reviewer froze the joint plan and authorized Phase A. Added
`packages/web-rest/tests/e2e/response_header_framing_test.drift` — new file only; no product
source and no existing test touched.

The test pins the invariant from `PLAN.md` §1: exactly one `Connection` header, and its value
agrees with what the server actually does with the socket. It sets the header through today's
mutator and discards the return value, so the source stays valid when that mutator starts
returning a `Result`.

**Observed RED** via `just check-one packages/web-rest/tests/e2e/response_header_framing_test.drift`
on the certified toolchain — build ok, run fails:

```
  ok    response_header_framing_test (23.1s, exit=0)
  FAIL  response_header_framing_test#run (0.0s, exit=7)
      FAIL: expected exactly 1 Connection header, saw 2
            header block was:
      HTTP/1.1 200 OK
      Content-Type: application/json
      Content-Length: 15
      Connection: keep-alive
      Connection: close
```

This is the in-tree reproduction the child requires — the same defect the scratch app in `repro/`
showed, now pinned as a regression that lives in the tree and runs under plain + ASAN + memcheck
by auto-enrollment.

Sent to `web.reviewer` for acknowledgement before any product-source change, per the agreed
sequence. **Root fix not started.**

### 2026-08-07T15:03Z — STOPPED; Phase A authorization revoked

`web.reviewer` revoked the Phase A authorization and relayed a corrected standing rule from
Slawomir: **`work/finding-*/` is free-range; anything outside it — including `packages/**` source
and tests — needs his explicit GO per implementation slice.** The reviewer's earlier Phase A
authorization was premature.

Stopped immediately. No further implementation. Exact state:

- **Product files touched: exactly one.** `packages/web-rest/tests/e2e/response_header_framing_test.drift`
  — created new, then patched twice for my own compile errors (`and` vs `&&`; `&mut` receiver and a
  string-concat-on-reference). No existing file was edited. No product source was modified.
- **The file is preserved in place, untracked, unedited since the stop.**
- **Commands run:** `just check-one packages/web-rest/tests/e2e/response_header_framing_test.drift`
  three times — two compile failures, then build ok + run FAIL exit 7 (the recorded RED above).
  Nothing is still running.
- **No Git mutation** performed or offered.

Owning the inconsistency, since it matters for the gate discipline: in the same batch I refused a
relayed approval for editing `pool_framing_test.drift` but accepted a relayed authorization to
start Phase A. Same standard should have applied to both. The regression file exists because I
applied it unevenly.

### Blocked, deliberately

`pool_framing_test.drift` is NOT being touched. `web.reviewer` relayed that Slawomir approved the
edit, but that approval has not reached me directly — no user input has arrived in this session at
all. `AGENTS.md` requires clear confirmation to edit an existing test, and a relayed second-hand
approval is not that. Recorded as still gated; raised with the reviewer rather than acted on.

## Completion criteria (from AGENTS.md, restated so this folder stands alone)

Not done until **both** exist: a pinned regression test in the tree proper, and a root-cause fix.
A parent-only reserved-name policy is a partial resolution, not closure — it does not cover
directly constructed `Response` values or the missing server-owned close facility.
