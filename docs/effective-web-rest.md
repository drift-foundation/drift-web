# Effective web-rest Usage

Audience: application developers integrating `web.rest`.

Status: refreshed for `web.rest` 0.7. Code examples use the real public API (free functions on `rest`, e.g. `rest.add_middleware(app, mw)`).

## Design Intent

- Primary app UX: throws-style handlers.
- Post-MVP extension: public `nothrow + Result` handler registration.
- Single bootstrap path: builder only.
- Middleware is explicit:
  - `add_middleware(...)` (and `add_route_group_middleware(...)`) for wrapping middleware — onion-shaped enter/exit, brackets the handler on every termination path
  - `add_route_group_guard(...)` for access/precondition gates (pre-only, short-circuits on Err)
- (Removed in 0.4: the pre-only `add_filter` primitive — its use cases are subsumed by global `add_middleware`.)

Pinned public/normalized callback types:
- `RestHandler = fn(req: &Request, ctx: &mut Context) -> Response`
- `RestGuard = fn(req: &Request, ctx: &mut Context) nothrow -> core.Result<Void, rest.RestError>`
- `RestMiddleware = Callback3<&Request, &mut Context, NextFn, core.Result<Response, RestError>>` where `NextFn = Callback2<&Request, &mut Context, core.Result<Response, RestError>>`
- Internal router callback: `RestRouteCallback = fn(req: &Request, ctx: &mut Context) nothrow -> core.Result<Response, rest.RestError>`

## Canonical Bootstrap Shape

```drift
import std.core as core;
import std.concurrent as conc;
import web.rest as rest;

pub fn main() nothrow -> Int {
	val timeout = conc.Duration(millis = 5000);
	var b = rest.new_app_builder();
	rest.bind(b, "0.0.0.0", 8080);
	match rest.build_app(move b) {
		core.Result::Err(_) => { return 1; },
		core.Result::Ok(a) => {
			var app = move a;
			// register middleware, routes, route groups here, then:
			match rest.start(move app, timeout) {
				core.Result::Err(_) => { return 2; },
				core.Result::Ok(running) => {
					var rs = move running;
					// app's main loop / wait-for-signal goes here.
					match rest.shutdown(rs) {
						core.Result::Err(_) => { return 3; },
						core.Result::Ok(_) => { return 0; }
					}
				}
			}
		}
	}
}
```

Notes:
- `rest.bind(builder, host, port)` is required at least once before `build_app`.
- Multiple binds are allowed.
- `rest.start(move app, timeout)` consumes the App by value, spawns the serve loop on a VT fiber, and returns `RunningServer`. App registration (routes, middleware, guards) must be complete before `start`.

## Hello API (Throws-Style Primary)

```drift
import std.core as core;
import std.concurrent as conc;
import web.rest as rest;
import web.rest.events as events;

fn _health(req: &rest.Request, ctx: &mut rest.Context) -> rest.Response {
	return rest.json_response(200, "{\"ok\":true}");
}

fn _me(req: &rest.Request, ctx: &mut rest.Context) -> rest.Response {
	match rest.require_principal(ctx) {
		core.Result::Ok(p) => { return rest.json_response(200, "{\"sub\":\"" + p.sub + "\"}"); },
		core.Result::Err(e) => {
			throw events:RestUnauthorized(tag = "missing-principal", message = e.message, fields_json = "{}");
		}
	}
}

pub fn main() nothrow -> Int {
	val timeout = conc.Duration(millis = 5000);
	var b = rest.new_app_builder();
	rest.bind(b, "0.0.0.0", 8080);
	match rest.build_app(move b) {
		core.Result::Err(_) => { return 1; },
		core.Result::Ok(a) => {
			var app = move a;

			// Wrapping middleware that runs on every request (audit, tracing, etc.).
			// rest.add_middleware(app, request_id_mw());

			// Health route — no JWT required.
			match rest.add_throws_route(app, "GET", "/health", core.callback_throw2(_health)) {
				core.Result::Err(_) => { return 2; },
				core.Result::Ok(_) => {}
			}

			// /v1 group with JWT guard.
			match rest.add_route_group(app, "/v1") {
				core.Result::Err(_) => { return 3; },
				core.Result::Ok(rg) => {
					// rest.add_route_group_guard(app, rg, jwt_hs256_guard(shared_secret()));
					match rest.add_route_group_throws_route(app, rg, "GET", "/me", core.callback_throw2(_me)) {
						core.Result::Err(_) => { return 4; },
						core.Result::Ok(_) => {}
					}
				}
			}

			match rest.start(move app, timeout) {
				core.Result::Err(_) => { return 5; },
				core.Result::Ok(rs) => {
					var running = move rs;
					// (production code blocks here until a shutdown signal)
					match rest.shutdown(running) {
						core.Result::Err(_) => { return 6; },
						core.Result::Ok(_) => { return 0; }
					}
				}
			}
		}
	}
}
```

## Result-Style Handler Registration

For handlers that prefer `nothrow + Result` over `throws -> Response`, register via `rest.add_route` / `rest.add_route_group_route` and `core.callback2(...)`:

```drift
fn _me_result(req: &rest.Request, ctx: &mut rest.Context) nothrow -> core.Result<rest.Response, rest.RestError> {
	match rest.ctx_get<type rest.Principal>(ctx) {
		Optional::Some(p) => { return core.Result::Ok(rest.json_response(200, "{\"sub\":\"" + p.sub + "\"}")); },
		Optional::None => { return core.Result::Err(rest.rest_error(401, "unauthorized", "missing-principal", "no principal in context")); }
	}
}

// match rest.add_route(app, "GET", "/me", core.callback2(_me_result)) { ... }
```

Both styles compose with middleware identically — the framework converts typed-throw responses to `Result::Err` (via `_dispatch_throws`) before the next-fn returns inside an onion layer.

## Request Accessors

- `rest.path_param(req, name) -> core.Result<String, rest.RestError>`
- `rest.query_param(req, name) -> Optional<String>`
- `rest.require_query_param(req, name) -> core.Result<String, rest.RestError>` (adds field info on missing)
- `rest.body_json(req) -> core.Result<json.JsonHandle, rest.RestError>` (returns a JsonHandle — Arc-backed, O(1) clone; dispatch caches the parse, so multiple calls in the same request are free)

## Error Envelope (Pinned)

Client payload fields:
- `event`
- `tag`
- `event_id`
- `fields` (`Map<String, String>`)

JWT expiry example:

```json
{
  "event": "unauthorized",
  "tag": "jwt-expired",
  "event_id": "evt-01H...",
  "fields": {}
}
```

Validation example:

```json
{
  "event": "request-invalid",
  "tag": "validation-failed",
  "event_id": "evt-01H...",
  "fields": {
    "email": "invalid-format"
  }
}
```

No localized English message is required in client payload by default.

## Response Headers (0.7)

The server owns response framing. `Connection`, `Content-Length`, `Content-Type`,
`Transfer-Encoding`, `Trailer`, `TE`, `Upgrade`, `Keep-Alive` and `Proxy-Connection` are written or
governed by web-rest itself, so an application copy of one would put a second, contradicting field on
the wire — the response-splitting and request-smuggling class, not untidy output. Setting any of them
is rejected rather than appended.

Application headers therefore go through a validating mutator that reports rejection instead of
silently accepting it:

```drift
var resp = rest.json_response(200, body);
match rest.with_response_header(resp, "Set-Cookie", "sid=abc; Path=/") {
	core.Result::Err(e) => { /* e.tag, e.name */ },
	core.Result::Ok(_) => {}
}
```

`HeaderError` carries a stable `tag` and the offending header `name`. The tag values are:

| tag | meaning |
| --- | --- |
| `invalid-header-name` | not a valid RFC 9110 token (empty, space, colon, non-ASCII, …) |
| `invalid-header-value` | contains NUL, CR, LF, another C0 control, or DEL |
| `server-owned-header` | a name web-rest owns; see the list above |

Precedence is first-match in that order, so a malformed name reports as malformed even when it looks
reserved. The rejected *value* is never copied into the error. Values may be empty, may contain SP
and HTAB, and may carry UTF-8 above ASCII; leading and trailing spaces are preserved rather than
stripped. `Set-Cookie` is deliberately not reserved — duplicates and their order are preserved
exactly.

### Closing the connection

Do not write `Connection: close`. Ask the server:

```drift
rest.close_response_connection(resp);
```

One decision drives both the emitted `Connection` header and the socket's lifetime, so the response
cannot advertise a close the server does not honor, nor a keep-alive it does not keep.

### Headers on errors

Errors carry headers the same way, through the same policy, and they survive on **both** error
routes — the returned `Result::Err(RestError)` and the thrown `RestError` crossing the dispatch
boundary:

```drift
var err = rest.rest_error(503, rest.EVENT_UNAVAILABLE, "svc-unavailable", "try later");
match rest.with_error_header(err, "Retry-After", "120") {
	core.Result::Err(e) => { /* e.tag, e.name */ },
	core.Result::Ok(_) => {}
}
return core.Result::Err(move err);
```

`with_error_header` is atomic on failure: an invalid or reserved pair leaves the error's existing
header state byte-for-byte unchanged, so one fumbled header does not discard the ones already set.
`Retry-After` is deliberately not reserved, since the 503 contract depends on it.

Typed events (`RestBadRequest`, `RestConflict`, …) carry no header state and convert headerless.

### Status vocabulary

`EVENT_UNAVAILABLE` (`"unavailable"`) joins the existing event constants, and the status line now
spells `422 Unprocessable Content` and `503 Service Unavailable` rather than falling back to
`Unknown`.

## Routing Policy (Pinned)

- Path parameters use `{name}` syntax: `/users/{id}`
- Route matching is case-sensitive.
- Canonical static paths are lowercase.
- No automatic redirect for non-canonical casing by default.

## Next

Derive UX acceptance tests directly from this document:
1. `GET /health` success.
2. `GET /v1/me` unauthorized/success via JWT guard.
3. Invalid input path returning `request-invalid` envelope with `fields`.
