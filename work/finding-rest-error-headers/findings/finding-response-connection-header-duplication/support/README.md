# Finding-local evidence: the proposed regression and its observed RED

`response_header_framing_test.drift.proposed` is a byte-identical copy of the regression that was
written to `packages/web-rest/tests/e2e/response_header_framing_test.drift` before the
authorization boundary was corrected. This folder is the immutable pin of the initial behavioral
RED. After Phase A was explicitly authorized on 2026-08-11, the package test was extended for the
complete signed-off matrix; it is no longer expected to match this historical copy.

    sha256  4b07bf6813e9212faa09272991a749c2aa1b55db50b43b2eea83726a8494638a
    (identical for both copies when RED was verified 2026-08-07)

Note: the initial package copy was also the hash-pinned attachment on Baton message
`95c8944c2071e00b206eaa41b3423b39`. The finding-local copy above preserves those exact bytes even
though the authorized in-tree regression has since evolved.

## Observed RED

Command, run on the certified toolchain
(`DRIFT_TOOLCHAIN_ROOT=~/opt/drift/certified/current/toolchain`,
`DRIFT_PKG_ROOT=~/opt/drift/certified/current/pkgs`):

    just check-one packages/web-rest/tests/e2e/response_header_framing_test.drift

Result:

    ok    response_header_framing_test (23.1s, exit=0)
    FAIL  response_header_framing_test#run (0.0s, exit=7)
        FAIL: expected exactly 1 Connection header, saw 2
              header block was:
        HTTP/1.1 200 OK
        Content-Type: application/json
        Content-Length: 15
        Connection: keep-alive
        Connection: close

Build succeeds; the run fails on the invariant. Exit code 7 is this test's code for "wrong number
of `Connection` headers".

## What the test asserts

Invariant: **exactly one `Connection` header, and its value agrees with what the server actually
does with the socket.**

- Part 1 counts `\r\nConnection: ` occurrences in the **header block only**, so the body can never
  contribute a false match.
- Part 2 reuses the same socket for a second request and requires agreement: advertised `close`
  means the socket must not serve again; advertised `keep-alive` means it must.

Today it fails at part 1 before reaching part 2. After the root fix both hold: one server-owned
`Connection: keep-alive`, socket serves again, consistent.

## Two implementation details that are easy to get wrong

- Reading is deliberately **not** read-to-EOF. On a kept-alive socket there is no EOF, and the test
  must observe the socket staying open; it reads until the header terminator with a bounded round
  cap instead.
- The request deliberately does **not** send `Connection: close`. Doing so would set `conn_close`
  from the request side and mask the defect entirely.
- The handler sets the header through today's mutator and **discards the return value**, so the
  file stays valid when `with_response_header` starts returning `Result` — no edit needed to this
  test at that point.

## Compile errors hit while writing it (recorded so the next author skips them)

- Drift spells boolean conjunction `and` / `or` / `not` (§9.2 operator keywords); `&&` parses as a
  bitwise operator and fails with `bitwise operators require Uint or Uint64 operands`.
- `TcpStream::write`/`read` need a `&mut` receiver; a `&net.TcpStream` parameter fails with
  `no matching method 'write' for receiver Ref<...>`.
- `"literal" + path` where `path: &String` does not type — the result is `Unknown` and every
  downstream use fails. Build the whole request string at the call site and pass it as `&String`.
