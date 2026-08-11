# `headers_json` codec — compiled shape

Answers parent review item 5 (`review-2026-08-07T15-19-34Z.md`): prove the nested ordered JSON
encode/decode shape against the real `std.json` ownership API before Phase B relies on it, and pin
one reuse boundary so `errors.drift` and `response.drift` cannot grow two incompatible decoders.

`headers_codec_spike.drift` — standalone, no package deps, no repo source involved.

    DRIFTC=~/opt/drift/certified/current/toolchain/bin/driftc
    "$DRIFTC" --target-word-bits 64 --entry spike::main headers_codec_spike.drift -o /tmp/codec && /tmp/codec

**Observed 2026-08-07, certified 0.35.0+abi22 — compiles, runs, all cases pass:**

    ok empty encode = []
    encoded: [["Set-Cookie","a=1"],["Set-Cookie","b=2"],["Retry-After","30"]]
    ok roundtrip preserves order and duplicates
    ok empty list        ok blank string      ok object not array
    ok scalar            ok ragged pair       ok three-element pair
    ok non-string value  ok flat array        ok truncated json
    codec spike: all cases passed

## One carrier — length mismatch is unrepresentable

The first cut of this spike took `(keys: &Array<String>, values: &Array<String>)` and indexed
`values[i]` while iterating `keys.len`, so a caller could pass mismatched lengths and index out of
range. Reworked (and recompiled) so there is nothing to validate:

    struct HeaderPairs { keys: Array<String>, values: Array<String> }
    fn new_pairs() nothrow -> HeaderPairs
    fn push_pair(p: &mut HeaderPairs, name: String, value: String) nothrow -> Void
    fn pair_count(p: &HeaderPairs) nothrow -> Int

Every `push_pair` adds exactly one name and one value, and both directions take or return the
carrier. Two independent arrays never cross an API boundary, so mismatch cannot be constructed
rather than being detected and rejected. `Decoded { ok: Bool, pairs: HeaderPairs }`.

## The proven API shape

Encode:

    var arr = json.new_array();
    var pair = json.new_array();
    pair.push(json.JsonNode::String(p.keys[i]));
    pair.push(json.JsonNode::String(p.values[i]));
    arr.push(pair.to_node());
    return json.encode_compact(arr.to_node());

Decode (strict, all-or-nothing):

    json.parse(text)          -> core.Result<JsonNode, _>
    node.into_array()         -> Optional<JsonArray>       // owned
    arr.len()                 -> Int                        // METHOD on JsonArray
    arr.get(i)                -> Optional<&JsonNode>
    entry.as_array()          -> Optional<&Array<JsonNode>> // borrowed
    pair.len                  -> Int                        // FIELD on Array<JsonNode>
    pair[0].as_string()       -> Optional<String>

**Trip-up worth pinning:** `JsonArray::len()` is a *method*, while the `&Array<JsonNode>` returned by
`as_array()` exposes `.len` as a *field*. Both appear in the same decode loop. Getting this wrong is
a compile error, not a silent bug, but it costs a build cycle.

**No `JsonConfig` is needed here.** `errors.drift::add_field` uses `_canonical_config()` with
`OrderedLexUtf8` because `fields_json` is an *object*, whose key order must be canonical. This
encoding is an *array*, and arrays already preserve insertion order, so plain `encode_compact` is
sufficient.

(An earlier draft of this file claimed the config "would reorder headers". That was wrong —
`OrderedLexUtf8` governs object-key ordering and does not touch JSON array elements. Corrected on
reviewer challenge; the conclusion is unchanged, the reason is narrower.)

## Rejection coverage — eight rejection inputs (all Observed)

`[]` is listed for completeness but is a **success** case (empty list), not a rejection.

| Input | Result |
|---|---|
| `[]` | ok, zero pairs |
| `""` | rejected (parse failure) |
| `{}` | rejected (object, not array) |
| `7` | rejected (scalar) |
| `[["A"]]` | rejected (ragged pair) |
| `[["A","B","C"]]` | rejected (three elements) |
| `[["A",7]]` | rejected (non-string value) |
| `["A","B"]` | rejected (flat, not pairs) |
| `[["A","B"]` | rejected (truncated) |

All-or-nothing: any bad entry rejects the whole list. No partial application, so a malformed tail
cannot leak a validated head into a response.

**Structural validity is not sufficient.** This spike proves JSON *shape* only. A structurally
perfect list can still hold a pair whose name is invalid or reserved, or whose value carries CR, LF,
or NUL. `decode_header_pairs` must therefore run `validate_header` over **every decoded pair**, not
just the pair a caller is appending — see the parent `EXECUTION.md` §3.

## Reuse boundary

Both helpers live in **`headers.drift`**, beside the validation policy, and are used by both
`errors.drift` (`with_error_header`) and `response.drift` (`error_envelope`):

    pub struct HeaderPairs { keys: Array<String>, values: Array<String> }
    pub struct DecodedHeaders { ok: Bool, pairs: HeaderPairs }

    pub fn new_header_pairs() nothrow -> HeaderPairs
    pub fn push_header_pair(p: &mut HeaderPairs, name: String, value: String) nothrow -> Void
    pub fn header_pair_count(p: &HeaderPairs) nothrow -> Int
    pub fn encode_header_pairs(p: &HeaderPairs) nothrow -> String
    pub fn decode_header_pairs(text: &String) nothrow -> DecodedHeaders

Both are plain `pub struct`s — **not** `pub error` — so they may hold `Array<String>`. (The
projectability limit in `../projectability-matrix/` applies only to `pub error` fields.)

`decode_header_pairs` runs `validate_header` on every decoded pair, so `ok` means *structurally and
semantically* valid. There is no shape-only success.

Placing them in `headers.drift` rather than `errors.drift` is deliberate: `error_envelope` lives in
`response.drift`, so an `errors.drift`-owned decoder would make `response.drift` depend on
`errors.drift` for decoding while already depending on `headers.drift` for validation — two entry
points into the same contract, which is exactly the two-incompatible-decoders outcome the review
asked to prevent.

## Note on the spike source

The spike's `check()` helper takes `label: &String` and dereferences it (`*label`) for
concatenation, because `"literal" + label` where `label: &String` does not type — the same
constraint recorded in the child finding's `support/README.md`. Kept as-is so the file compiles
exactly as shown.
