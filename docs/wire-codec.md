[← Back to README](../README.md) · Previous: [Schemas & Validation](schemas-and-validation.md) · Next: [Physical Binary Layouts](physical-layouts.md)

# Binary Wire Codec & Record Evolution

Use Wire when you control both ends of a binary message. Shape writes a header and identifies each field by name or numeric ID. If an existing format already specifies the position of every byte, use [Layout](physical-layouts.md).

[Set up the example workspace](../README.md#run-the-guides-from-a-checkout), then copy the Blood blocks below into `guide_tests.blood` in order. Run `blood test -k "guide:"` after any block.

## Contents

- [Tagged binary encoding (`@derive(shape.Codec)`)](#tagged-binary-encoding-deriveshapecodec)
- [Preserving unknown fields with `shape.Record<T>`](#preserving-unknown-fields-with-shaperecordt)
- [Limits and wire options](#limits-and-wire-options)
- [Verified compact mode](#verified-compact-mode)
- [Typed `WireError` diagnostics](#typed-wireerror-diagnostics)

## Tagged binary encoding (`@derive(shape.Codec)`)

Give the message a stable name and each field a permanent number. Here the number `2` continues to identify the limit even if the Blood field is renamed.

```blood
namespace example

@derive(shape.Codec, Copy, Eq, Show)
@shape.Codec(name: "lake.scan", version: 1)
pub struct Scan {
    @shape.field(id: 1)
    pub partition: u32
    @shape.field(id: 2)
    pub limit: u32
}

test "guide: round trip a scan" {
    let req = Scan { partition: 7, limit: 1000 }
    let bytes = shape.encode(req)?
    assert shape.decode<Scan>(bytes)? == req
    bytes.push(0)
    assert (try shape.decode<Scan>(bytes)) is .Err(.TrailingBytes { .. })
}
```

**Decoding preserves the supplied values.** To enforce rules, derive `shape.Validator` or `shape.Schema` alongside `shape.Codec` and call `value.validate()?`. Use `shape.clean(move value)?` if you also want normalization. See [choosing a derive](schemas-and-validation.md#narrow-derives).

Supported building blocks include booleans, signed and unsigned 8–64 bit integers, `f32`, `f64`, `str`, `Option<T>`, `Vec<T>` and `Map<str, T>` where each contained type implements `shape.WireCodec`.

`@shape.Codec(...)` is optional. Its default name is the fully qualified Blood type name and its default version is `0`. Set them explicitly for persistent data, including when you also set `@shape.Schema(name: ...)`. Keep the **same name** across versions. A version number identifies the writer and does not run a migration.

Use the following options to control the header and field tags.

- `name: "..."` — logical model identity written to codec metadata.
- `version: 1` — schema version tag encoded in the message header.
- `field_case: .CamelCase` — wire naming convention for string-tagged fields.
- `numeric_only` — require numeric `@shape.field(id: ...)` on every field.
- `key: "id"` — stable element key used when rewriting `Vec<Item>` inside `shape.Record<T>`.

## Preserving unknown fields with `shape.Record<T>`

Plain `decode` skips unknown fields by default. If you encode the value again, they are gone. Use `decode_record` and `encode_record` when a service edits messages written by a newer version.

Here a V1 service changes `limit`. The V2 client gets back its original `zone` even though V1 has no such field.

```blood
@derive(shape.Codec)
@shape.Codec(name: "lake.scan", version: 2)
pub struct ScanV2 {
    @shape.field(id: 1)
    pub partition: u32
    @shape.field(id: 2)
    pub limit: u32
    @shape.field(id: 3)
    pub zone: str
}

test "guide: keep a newer field through an older editor" {
    let bytes = shape.encode(ScanV2 { partition: 7, limit: 1000, zone: "west" })?
    let rec = shape.decode_record<Scan>(bytes)?
    rec.value.limit = 500
    let updated = shape.decode<ScanV2>(shape.encode_record(rec)?)?
    assert updated.limit == 500 && updated.zone == "west"

    let plain = shape.decode<Scan>(bytes)?
    assert (try shape.decode<ScanV2>(shape.encode(plain)?)) is .Err(.IncompatibleSchema { .. })
}
```

For an editable `Vec<Item>` field, put `@shape.Codec(key: "id")` on `Item` and keep that key nonempty, unique and stable. The same rule applies when an element has a missing field with a default. Shape refuses ambiguous edits when unknown fields cannot be matched to the right element. It also refuses unknown data in unsupported positions, such as map values, enum payloads or more deeply nested collections. On `RewriteRefused`, keep the original bytes and use a reader that understands the newer data. Falling back to plain decoding can lose it.

## Limits and wire options

Pass explicit `shape.WireLimits` to `shape.encode_with` / `shape.decode_with` (or `shape.decode_record_with` / `shape.encode_record_with`), or pass `shape.WireOptions` to `shape.encode_options` / `shape.decode_options` (and `decode_record_options` / `encode_record_options`).

```blood
test "guide: refuse an oversized input before decoding" {
    let bytes = shape.encode(Scan { partition: 7, limit: 1000 })?
    let limits = shape.WireLimits { max_input_bytes: bytes.len() - 1 }
    assert (try shape.decode_with<Scan>(bytes, limits)) is .Err(.LimitExceeded { .. })
}
```

### Default `shape.WireLimits`

| Field | Default | Meaning |
|---|---|---|
| `max_input_bytes` | `8_388_608` (8 MiB) | Maximum encoded input byte length |
| `max_output_bytes` | `8_388_608` (8 MiB) | Maximum encoded output byte length |
| `max_depth` | `64` | Maximum nested container depth |
| `max_items` | `65_536` | Maximum cumulative collection items |
| `max_unknown_bytes` | `1_048_576` (1 MiB) | Maximum unknown bytes retained in `Record<T>` |
| `max_path_bytes` | `512` | Maximum diagnostic path length in `WireError` |

### `shape.WireOptions`

| Field | Default | Meaning |
|---|---|---|
| `limits` | `WireLimits.default()` | Limits on encoded bytes, collection items, depth and retained data. Temporary allocations can require additional memory. |
| `numeric_only` | `false` | Require numeric tags on every struct field; refuse untagged fields with `MissingTag` |
| `field_ids` | `Map.new()` | External mapping from canonical wire field name to numeric field ID |
| `required_features` | `0` | Required feature bitmask emitted in the message header |
| `supported_features` | `0` | Feature bitmask supported by the decoder; unknown required bits fail with `UnknownRequiredFeature` |
| `deny_unknown_fields` | `false` | Reject unknown fields on decode instead of skipping or retaining them |

## Verified compact mode

Compact messages omit field tags. Send or store the **writer’s** `CompactDescriptor` separately. `decode_compact` compares the supplied descriptor with the reader’s before decoding. Generating both descriptors from the reader would only compare the reader with itself. Use tagged Wire for rolling upgrades.

```blood
test "guide: verify the writer's compact descriptor" {
    let req = Scan { partition: 7, limit: 1000 }
    let writer = shape.compact_descriptor<Scan>()
    let compact = shape.encode_compact(req)?
    assert shape.decode_compact<Scan>(compact, writer)? == req
    assert (try shape.decode_compact<ScanV2>(compact, writer)) is .Err(.IncompatibleSchema { .. })
}
```

## Typed `WireError` diagnostics

Match the `shape.WireError` variant to decide how to recover. Each has a bounded `path`, optional byte offset `at` and readable `message`. A wire format version failure concerns the envelope. A schema version identifies the writer within that envelope.

| Variant | When it occurs |
|---|---|
| `Malformed` | Truncated frames, invalid varints or UTF-8, or a mismatched field wire type |
| `UnsupportedVersion` | Wire version header does not match what the decoder supports |
| `LimitExceeded` | Input, output, depth, item count, or retained unknown bytes exceeded `WireLimits` |
| `IncompatibleSchema` | Missing required field, incompatible model name or compact descriptor mismatch |
| `UnknownRequiredFeature` | Header requests a feature bit absent from `supported_features` |
| `MissingTag` | A field needs a numeric tag under `numeric_only` |
| `DuplicateTag` | Duplicate field tag encountered in the same struct frame |
| `TrailingBytes` | Unconsumed bytes remain after decoding a complete message |
| `RewriteRefused` | Unknown data cannot be preserved unambiguously |

---

[← Schemas & Validation](schemas-and-validation.md) · [README](../README.md) · [Physical Binary Layouts →](physical-layouts.md)
