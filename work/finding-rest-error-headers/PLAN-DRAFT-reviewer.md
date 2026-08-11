# Reviewer plan draft — child-first reconciliation

Status: **proposed for implementer challenge; not agreed; no implementation authorized.**

This draft responds to `RESEARCH-implementer.md` and the child `CORE_BUG`. It deliberately sequences the child root fix before the parent feature so findings remain serial and broader feature work stays paused until protocol/framing correctness is pinned and fixed.

## Decisions already supported by both research passes

- Parent is a feature request; child is `CORE_BUG`.
- `RestError` header storage must be required `headers_json: String`; arrays/structs/Optional are not `pub error`-projectable on 0.35.0.
- web-rest version is 0.7.0.
- One `headers.drift` validation policy serves `Response` and `RestError` mutators.
- Public mutators return `Result<Void, HeaderError>` with stable tags; names use RFC `tchar`; values reject C0 except HTAB plus DEL; reserved names are rejected case-insensitively; insertion order and duplicates are preserved.
- `EVENT_UNAVAILABLE = "unavailable"`; 503 reason phrase is `Service Unavailable`.
- Existing `pool_framing_test` behavior is not a contract; it relies on the child defect and needs a supported server-owned close path.

## Proposed answer to emission-path defense

Do not spread Result-returning serializer changes across the hot path. Instead, remove the bypass at the representation boundary in the 0.7 break:

1. Keep `Response.status` and `Response.body` public, but make its header arrays private to `web.rest.response`.
2. Expose read-only header count/key/value helpers for `web.rest.http`; their returned borrows derive from `&Response` and satisfy Drift's escape rule.
3. Route all application appends through Result-returning `with_response_header`, backed by `headers.drift`.
4. Add a private `close_connection: Bool` field initialized false plus a clearly server-owned public mutator (name to settle, suggested `close_response_connection`) and internal read accessor. A response can request close without writing a `Connection` field.
5. In `server.drift`, compute `close_after = request_conn_close || response_close_connection`, serialize exactly one matching server-owned `Connection` field, and apply the same boolean to socket lifetime.

Why this shape: external direct `Response(...)` construction can no longer smuggle unvalidated arrays, so the serializer receives only module-produced header state. It also avoids silently dropping or converting arbitrary junk at the last line. This is a public shape break, but 0.7.0 is already required and the break should be documented explicitly.

`RestError` remains publicly constructible because `pub error` requires projectable fields. Its `headers_json` decoder in `error_envelope` must validate the full encoded entry list defensively. Malformed JSON, wrong shapes, unequal/missing pair elements, or any invalid/reserved header must fail into a safe standard 500 envelope with the current `event_id` and no application headers; raw bytes are never spliced. The public `with_error_header` setter remains the observable rejection path.

## Phase A — activate and close the child CORE_BUG

1. **Regression first, observed RED:** add new `packages/web-rest/tests/e2e/response_header_framing_test.drift`. Using the current public setter as a discarded call keeps the test source valid before/after the Result signature change. A raw client asserts an application attempt to set `Connection` produces exactly one server-owned header and that advertised lifetime matches actual socket lifetime. Current 0.6.5 must fail with two contradictory fields/socket survival.
2. Add boundary cases in that new target for application `Content-Length` and `Transfer-Encoding`; no duplicate/conflicting framing bytes may reach the wire.
3. Add `headers.drift`, `HeaderError`, private Response header storage/read accessors, Result-returning `with_response_header`, the explicit response-close flag/API, and server propagation of the close decision.
4. Add a positive server-owned close case: exactly one `Connection: close` and EOF after the response.
5. With explicit user approval, rework existing `pool_framing_test.drift` to use the supported close API. Preserve its client-pool assertions; remove its dependency on malformed output.
6. Run focused target(s), plain/ASAN/memcheck coverage via full `just test`, then child review. Close the child only with the pinned regression and root fix both present.

## Phase B — parent RestError feature, only after child closes

1. **Public-API/live regression first, observed RED:** add `packages/web-rest/tests/unit/error_headers_test.drift` and `packages/web-rest/tests/e2e/rest_error_headers_test.drift` before source support. Record the missing API/field compile failure.
2. Add required canonical `headers_json: String = "[]"` initialization through `rest_error`; no field default is possible. Encoding is an ordered JSON array of two-element `[name, value]` arrays so duplicates/order survive.
3. Add Result-returning `with_error_header`; use the same `HeaderError`/validation module as Response.
4. Decode/validate in `error_envelope`, copying validated pairs into private Response storage. Preserve headerless envelope bytes and behavior exactly.
5. Copy `headers_json` through caught `RestError` in `_dispatch_throws`; initialize all typed REST event conversions headerless.
6. Add/export `EVENT_UNAVAILABLE`; add the 503 reason phrase.
7. Add `tests/consumer/rest_error_headers_test.drift` and register it in the consumer plan. Cover facade-only setter error matching, returned-error live 503 + `Retry-After`, thrown-error preservation, standard envelope parity, ordered duplicates, invalid names/values/reserved names, and malformed direct `RestError` construction failing safely.
8. With explicit user approval, update the two existing defensive `RestError(...)` fixtures for the required new field.
9. Update web-rest docs and 0.7 break notes; bump manifest to 0.7.0; reseal web-rest; run `just test`, `just stress`, `just perf-smoke`, and `just trust-check`.

## Non-blocking toolchain question

The spec/compiler disagreement about Optional/struct Diagnostic projectability remains documented evidence for the lang team. It is not a reason to delay this plan or label `headers_json` a workaround: ordered encoded headers are a sound public error carrier independently.

## Authorization gate

Repository policy requires Slawomir's explicit confirmation before editing existing tests. Required existing-test edits are exactly:

- `packages/web-client/tests/e2e/pool_framing_test.drift` — replace malformed custom `Connection` injection with the server-owned close API.
- `packages/web-rest/tests/unit/validation_test.drift` — add the required `headers_json` field to two defensive direct-construction fixtures.

No implementation begins until K agrees to this plan shape and that test-edit confirmation is received.
