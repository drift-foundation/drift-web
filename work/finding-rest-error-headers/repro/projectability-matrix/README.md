# `pub error` field projectability — full matrix

Extends the single-case spike in `../pub_error_array_projection.drift` (reviewer) to the whole
question: *which field types can a `pub error` carry, and does the `_dispatch_throws` shape still
work for them?* Author: `web.implementer`. Observed 2026-08-07.

Each file is standalone — no package deps, no repo source involved.

    DRIFTC=<toolchain>/bin/driftc
    "$DRIFTC" --target-word-bits 64 --entry spike::main <file> -o /tmp/out

| File | Declaration under test | Result |
|---|---|---|
| `a_array_field.drift` | `keys: Array<String>` | rejected — `field 'keys' (type 'Array') is not projectable [E_PUB_ERROR_FIELD_NOT_PROJECTABLE]` |
| `b_struct_of_arrays.drift` | field of a `pub struct` holding two `Array<String>` | rejected — `(type 'Headers') is not projectable` |
| `c_struct_of_strings.drift` | field of a `pub struct` holding only two `String`s | rejected — `(type 'Pair') is not projectable` |
| `d_optional_field.drift` | `opt: Optional<String>` | rejected — `(type 'Optional') is not projectable` |
| `e_scalars_throw_catch_reconstruct.drift` | `Int` + `String` + `Bool`; thrown, caught `catch spike:E5(e)`, reconstructed field by field | **compiles and runs**, prints the reconstructed field |
| `f_field_default.drift` | `headers_json: String = ""` | rejected — parse error; `pub error` fields have no defaults |

Verified on **both** lanes, identical diagnostics:

- certified `~/opt/drift/certified/current/toolchain` (0.35.0+abi22)
- staged `~/opt/drift/staged/toolchain/drift-0.35.0+abi22`

The reviewer's single-case result also reproduces unchanged on the certified lane, so the
conclusion is not lane-specific.

## What this establishes

1. A `pub error` field must be a projectable scalar — `Int`, `String`, `Bool`. Header state on
   `RestError` must therefore be an **encoded String**; parallel arrays are impossible, and so is
   any wrapper struct.
2. Case E is the positive control: the throw → typed catch → field-by-field reconstruction shape
   that `app.drift::_dispatch_throws` uses is *not* the constraint. Only the field type is.
3. Case F: no field defaults, so adding a field to `RestError` must be supplied at every
   construction site — a source-shape break, hence web-rest 0.7.0.

## What is a language constraint vs. what looks like a gap

Case A (`Array`) is a coherent constraint: an array has no scalar diagnostic projection.

Cases C and D are different. `drift-lang-spec.md` §5.13.7 states that `Optional<T>` implements
`to_json` (Null for `None`, else `T.to_json()`) and that "structs without a custom implementation
default to a `JsonNode::Object` mapping each field name to `field_value.to_json()`". Both are
rejected here. Either the spec overstates the trait's reach or the projectability check is
narrower than intended. Recorded for the lang team; it does not block this finding, because the
encoded-String representation is sound independently.
