# Carrier boundary — consumable across modules without weakening the invariant

Answers parent review item 2 (`review-2026-08-07T15-33-41Z`): the previous draft declared
`pub struct HeaderPairs { keys, values }` without saying whether the *fields* were public. Drift
field visibility is explicit, and the two obvious readings both fail:

- fields private → `errors.drift` and `response.drift` cannot read `DecodedHeaders.ok` / `.pairs`
  or walk the pairs, so the plan is not implementable;
- fields public → foreign code can construct or mutate mismatched-length arrays, and
  "mismatch is unrepresentable" becomes false.

The boundary below satisfies both and is **compiled, not asserted**.

## The shape

    // headers.drift
    pub struct HeaderPairs {
        keys: Array<String>,      // PRIVATE
        values: Array<String>,    // PRIVATE
    }

    pub struct DecodedHeaders {
        pub ok: Bool,             // PUBLIC — consumers must branch on it
        pub pairs: HeaderPairs,   // PUBLIC — consumers must reach the pairs
    }

    pub fn new_header_pairs() nothrow -> HeaderPairs
    pub fn push_header_pair(p: &mut HeaderPairs, name: String, value: String) nothrow -> Void
    pub fn header_pair_count(p: &HeaderPairs) nothrow -> Int
    pub fn header_pair_name(p: &HeaderPairs, i: Int) nothrow -> &String
    pub fn header_pair_value(p: &HeaderPairs, i: Int) nothrow -> &String
    pub fn encode_header_pairs(p: &HeaderPairs) nothrow -> String
    pub fn decode_header_pairs(text: &String) nothrow -> DecodedHeaders

`DecodedHeaders`' fields are public; `HeaderPairs`' arrays are not. Access to the pairs is by
borrowed accessor only, and the sole way to add is `push_header_pair`, which takes a name and a
value together — so length equality is maintained by construction, from inside the owning module,
and cannot be broken from outside it.

## Files

| File | Role |
|---|---|
| `headers.drift` | the boundary (module `spike.headers`) |
| `consumer.drift` | a **second module** standing in for both `errors.drift` and `response.drift` |
| `negative.drift` | foreign construction with mismatched lengths — must be rejected |
| `negative2.drift` | foreign mutation of a private array — must be rejected |

    DRIFTC=~/opt/drift/certified/current/toolchain/bin/driftc
    "$DRIFTC" --target-word-bits 64 --entry spike.consumer::main headers.drift consumer.drift -o /tmp/ok && /tmp/ok
    "$DRIFTC" --target-word-bits 64 --entry spike.consumer::main headers.drift negative.drift  -o /tmp/n1   # must fail
    "$DRIFTC" --target-word-bits 64 --entry spike.consumer::main headers.drift negative2.drift -o /tmp/n2   # must fail

## Observed 2026-08-07, certified 0.35.0+abi22

**Positive — the consumer module does everything the plan requires:**

    Set-Cookie: a=1
    Set-Cookie: b=2
    Retry-After: 30
    rebuilt: [["Retry-After","30"]]
    consumer can branch, count, walk, rebuild, encode

It branches on `d.ok`, calls `header_pair_count`, walks name/value by borrowed accessor, builds a
fresh carrier via `new_header_pairs` + `push_header_pair` (the `with_error_header` rebuild path),
and encodes. All from a foreign module.

**Negative 1 — foreign construction with mismatched lengths (2 keys, 1 value):**

    error: field 'keys' is private [E-PRIVATE-FIELD]
    error: field 'values' is private [E-PRIVATE-FIELD]

**Negative 2 — foreign mutation of a private array:**

    error: field 'keys' is private [E-PRIVATE-FIELD]
    error: no matching method 'push' for receiver Unknown [E-AUTO-fdaccecc]

Both rejected. The invariant survives the boundary being usable.

## Note

`decode_header_pairs` here proves the *structural* path and the module boundary. In the real
`headers.drift` it also runs `validate_header` on every decoded pair before pushing — the spike
marks that point but does not implement the grammar, which is Phase A's. See parent `EXECUTION.md`
§3: `ok` must mean structurally **and** semantically valid, or a laundered unsafe pair can survive a
validated append.
