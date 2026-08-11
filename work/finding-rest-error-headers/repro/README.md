# `pub error` header-array planning spike

Observed on 2026-08-07 with `driftc 0.35.0+abi22`:

```text
work/finding-rest-error-headers/repro/pub_error_array_projection.drift:4:8: error: cannot synthesize `core.Diagnostic` for `pub error HeaderCarrier`: field 'keys' (type 'Array') is not projectable [E_PUB_ERROR_FIELD_NOT_PROJECTABLE]
```

Command:

```sh
/home/sl/opt/drift/staged/toolchain/drift-0.35.0+abi22/bin/driftc --target-word-bits 64 --entry main::main work/finding-rest-error-headers/repro/pub_error_array_projection.drift -o /tmp/drift-web-pub-error-array-projection
```

Conclusion: parallel `Array<String>` fields cannot be added to `RestError`; they cannot participate in the compiler-synthesized `Diagnostic`/throw projection required by a `pub error`. This is a supported language constraint, not a `CORE_BUG`. The plan needs a projectable owned field, with canonical `headers_json: String` the current recommendation.
