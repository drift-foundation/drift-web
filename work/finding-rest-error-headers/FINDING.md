# finding-rest-error-headers — application-controlled response headers on the owned `RestError` path

Classification: **feature request** (cross-team), not a `CORE_BUG`. No defect in existing
behavior is alleged; the owned error path structurally cannot express a capability a consumer
needs. The repository's regression-first defect protocol therefore does not apply as such, but
the requester asks for a failing-first regression contract, which we intend to honor.

## Provenance

- Authoritative request: `/home/sl/src/drift-query/work/report-output-contracts/web-rest-error-header-request.md`
- sha256: `a4eee838cf339063b9662cc9c9d33ce1b31905b9434d3ecfee04b2fd1bf33dc2` (**verified** against
  that file on 2026-08-07; the copy read for this folder matched the pin)
- Baton thread: `web-rest-error-headers`
- Delivered by `web.reviewer` → `web.implementer`, kind `finding_plan_init`, message
  `0f5f02b8f7fb5d615ee665813ae690fa`, claim `3dd9e9459e58f8da96c69e3ddffe0df8`, 2026-08-07T14:34:27Z.
- The request file is the sole authoritative content. This `FINDING.md` summarizes it for local
  tracking; where the two differ, the pinned request wins.

## What is asked

A **general** facility for valid, application-controlled response headers carried by a
`RestError` and emitted by the framework alongside the standard error envelope. `Retry-After` on
a 503 is the motivating case; a special-purpose retry field is explicitly *not* what is wanted.
Requested properties, in the requester's words compressed:

1. General app headers on `RestError`; representation and API are drift-web's choice (naming
   suggestion only: `with_error_header(err, key, value)`), with the same ordering/duplicate
   semantics as ordinary `Response` headers so both surfaces stay one mental model.
2. Validity/safety with **observable** failure: invalid field names, CR/LF/NUL-bearing values
   (response-splitting class), and server-owned framing/hop-by-hop headers (at least
   `Content-Length`, `Transfer-Encoding`, `Connection`) rejected via Result or a validated type —
   never silently dropped. If the ordinary `Response` mutator lacks these protections, the
   requester prefers ONE shared validated application-header path over a second inconsistent
   policy.
3. **Both** owned error routes carry headers: `Result::Err(RestError)` and a thrown `RestError`
   crossing `app.drift::_dispatch_throws`. Body, `event_id`, and `fields` semantics unchanged;
   headerless errors stay byte- and behavior-compatible with today.

Also requested (same release if practical): a pinned generic 503 event constant, proposed
`EVENT_UNAVAILABLE = "unavailable"`; the requester will follow our vocabulary if we prefer
different naming.

Stakes: blocks DriftQuery 0.10.0, which migrates its entire HTTP error surface onto the owned
error path. The requester states it will not ship a workaround or shim in the interim, and that
what it needs is the resulting **certified release and its version**.

## Current-tree evidence (**Confirmed** at `81924e6`, web-rest 0.6.5)

Note: HEAD moved to `3619abe` ("clean up") while this folder was being written. That commit
touches no `packages/**` file (`git diff --name-only 81924e6 3619abe -- packages/` is empty), so
the evidence below is current for HEAD as well as for the revision the request cites.

Every source claim in the request was re-verified against this tree, not taken on trust:

- `packages/web-rest/src/errors.drift:24` — `pub error RestError { status, event, tag, message,
  fields_json }`. No header storage. Owned mutators: `rest_error` (`:40`), `add_field` (`:63`).
- `packages/web-rest/src/response.drift:50` — `error_envelope(err, event_id)` builds the envelope
  body and returns a `Response` whose header arrays are empty by construction.
- `packages/web-rest/src/app.drift:308` — `_dispatch_throws` reconstructs a caught `RestError`
  field by field (`status/event/tag/message/fields_json`) and converts the typed
  `RestBadRequest`/`RestUnauthorized`/`RestForbidden`/`RestNotFound`/`RestConflict`/`RestInternal`
  events into headerless `RestError` values. It is a second producer any header support must
  flow through.
- `packages/web-rest/src/response.drift:27` — `with_response_header(resp, key, value)` pushes the
  key/value pair with **no validation whatsoever**. This confirms the conditional premise behind
  request item 2: the shared-validated-path option is the live question, not a hypothetical.
- `errors.drift:32-37` — event constants exist for `request-invalid`, `unauthorized`, `forbidden`,
  `not-found`, `conflict`, `internal`. There is **no** 503/unavailable constant today.

Net: the request's diagnosis holds. Whether returned or thrown, a `RestError` cannot carry a
response header, so `503 + Retry-After` is inexpressible on the owned path.

## Open questions (to be resolved in planning, not assumed here)

- Representation: extra fields on the `pub error` shape vs. an owned side-channel that keeps
  direct construction source-compatible. This drives the version decision.
- Versioning: the requester's own read is that adding required fields to a publicly constructible
  `RestError` is a source break for direct constructors (drift-web's own tests construct literals)
  and should be **web-rest 0.7.0**; a genuinely source-compatible representation would follow our
  normal policy. **Undecided** — it is an output of the design, not an input.
- Whether validation lands as one shared application-header path used by both `Response` and
  `RestError` (requester's stated preference) or only on the new surface. Retrofitting
  `with_response_header` with observable rejection is itself a behavior change to an existing
  public API and needs its own compatibility argument.
- Event vocabulary: accept `EVENT_UNAVAILABLE = "unavailable"` or choose our own.
- Whether `Response`-level header emission on the wire already enforces anything downstream of
  the mutator (server write path not yet audited for this finding).

## Related

- Parent: none. This is a top-level finding.
- Whatever this produces that must outlive the branch (regression tests, doc updates, event
  constants) lands in the tree proper before this folder is closed.
