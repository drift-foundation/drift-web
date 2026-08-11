# finding-response-connection-header-duplication

Parent: `work/finding-rest-error-headers/`.
Discovery context: found by `web.implementer` on 2026-08-07 while validating the reviewer's note
that `pool_framing_test.drift` sets `Connection: close` through the application header mutator.
Filed as a child because the parent's reserved-header policy is what closes the application-side
vector; the emission behavior below is independently defective and needs its own regression.

Classification: **`CORE_BUG`** — protocol/framing correctness on the response write path, reachable
through the public API. Per `AGENTS.md` this is reported before broader implementation continues;
completion requires a pinned regression **and** a root-cause fix.

## Observed

Certified web-rest 0.6.5 / toolchain ABI 22, scratch app (`repro/srv.drift`), raw socket client.
A handler that calls `with_response_header(resp, "Connection", "close")` on an ordinary 200
response produces:

```
HTTP/1.1 200 OK\r\n
Content-Type: application/json\r\n
Content-Length: 15\r\n
Connection: keep-alive\r\n
Connection: close\r\n
\r\n
{"closed":true}
```

Two facts, both reproduced:

1. **Two contradictory `Connection` headers in one response.** The server writes its own
   `Connection: keep-alive`, then appends the application's `Connection: close` verbatim.
2. **The server ignores the close it just advertised.** A second request sent on the same socket
   was served normally, so the connection stayed pooled server-side while the response told the
   client it was closing.

Run `repro/run.sh` to reproduce; it asserts the two-header condition and reports whether the
socket survives.

## Confirmed root cause

- `packages/web-rest/src/http.drift:333` `serialize_response_string` unconditionally emits
  `Content-Type`, `Content-Length`, and `Connection` (`keep-alive`/`close` from the `conn_close`
  argument), then appends every `Response.header_keys[i]/header_values[i]` pair verbatim. There is
  no reserved-name filter and no post-assembly check, so an application-supplied `Connection` is
  emitted alongside the server's own.
- `packages/web-rest/src/server.drift:313-316` derives `conn_close` from the **request**
  (`p.conn_close`) and sets `conns[i].close_after` from that same value. Nothing consults the
  response's headers, so an application `Connection: close` cannot influence the server's framing
  decision. Divergence between advertised and actual framing follows directly.

The same structural gap applies to any other server-owned or hop-by-hop field an application
supplies — `Content-Length` and `Transfer-Encoding` are the dangerous cases, since a duplicate or
conflicting framing header is a request-smuggling/response-splitting class hazard, not merely
untidy output. Only `Connection` is reproduced here; the others are **Inferred** from the same
code path and should be covered by the regression.

**A second instance of the same defect, currently latent (Confirmed by code path, not separately
reproduced):** `serialize_response_string` writes `Content-Type: application/json`
unconditionally, exactly as it writes `Connection`. An application calling
`with_response_header(resp, "Content-Type", …)` therefore produces a **second, contradicting
`Content-Type`** on the wire by the identical mechanism. Nothing in the tree does this today, which
is the only reason it has not surfaced. The reserved-name policy closes two instances of this bug,
not one.

Worth stating in the 0.7 release notes rather than leaving implicit: reserving `Content-Type` does
not remove a capability, because web-rest cannot serve a non-JSON response today and never could —
the serializer hardcodes the value. Reserving the name makes an existing limitation explicit
instead of introducing a new one.

## Why it has gone unnoticed

`packages/web-client/tests/e2e/pool_framing_test.drift:52` is the only in-tree consumer of this
behavior, and it passes: drift-web's own client is lenient enough to act on the `close` value. The
test therefore encodes the defect as if it were the contract — it exercises client pool eviction
by way of a malformed server response. **Observed**, not inferred: the scenario asserts only
status, body, and that a subsequent request succeeds.

## Relationship to the parent finding

The parent adds validated application headers with a reserved-name policy that rejects
`Connection`, `Content-Length`, and `Transfer-Encoding`. That closes the application-side vector
for the mutator path. It does **not** by itself fix:

- directly constructed `Response` values, whose public `header_keys`/`header_values` bypass any
  mutator; and
- the absence of a server-owned way to say "close this connection", which is the legitimate need
  `pool_framing_test.drift` was reaching for.

So this child does not close automatically when the parent lands, and must not be marked resolved
on that basis.

## Suggested resolution shape (Proposed — not agreed)

1. Reserved-name rejection in the shared validation module (parent's work).
2. A defensive filter or fail-closed check at the emission point in `serialize_response_string`,
   so a directly constructed `Response` can never splice a server-owned framing header. Silent
   dropping is the weaker option and conflicts with the parent's observable-failure principle;
   the reconciled parent plan should settle which failure mode applies here.
3. A server-owned close facility so an application can request connection close through a
   supported API that also sets `close_after`, rather than by writing a header.
4. Regression: raw-socket assertion that exactly one `Connection` header is emitted, that an
   application attempt to set one is rejected observably, and that a server-owned close both
   advertises `close` and actually closes.
5. Rework `pool_framing_test.drift` onto (3) or a narrow raw-server fixture. Editing that existing
   test requires the explicit confirmation `AGENTS.md` demands — a gate, not a detail.

## Files

- `repro/srv.drift`, `repro/run.sh` — minimal reproduction (scratch app, no repo source touched).
