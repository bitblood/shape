[← Back to README](../README.md) · Previous: [Binary Wire Codec](wire-codec.md) · Next: [Compatibility & Versioned Models](compatibility-and-versioning.md)

# Physical Binary Layouts & Extensions

Use `shape.Layout` when another reader expects bytes at fixed offsets. It works for a database page header, a column chunk footer or an index entry. Your application still handles variable-length rows, compressed blocks and I/O. For messages with evolving fields, see [Wire](wire-codec.md).

[Set up the example workspace](../README.md#run-the-guides-from-a-checkout). Copy each Blood block into `guide_tests.blood` in order and run `blood test -k "guide:"`.

## Contents

- [Fixed-offset structs (`@derive(shape.Layout)`)](#fixed-offset-structs-deriveshapelayout)
- [Validation guarantees and `LayoutError`](#validation-guarantees-and-layouterror)
- [Runtime `LayoutSpec` builder](#runtime-layoutspec-builder)
- [Comparing physical layouts (`compare_layouts`)](#comparing-physical-layouts-compare_layouts)
- [Format contracts (`FormatContract`)](#format-contracts-formatcontract)
- [Public extension contract](#public-extension-contract)

## Fixed-offset structs (`@derive(shape.Layout)`)

Annotate a struct with `@derive(shape.Layout)` and `@shape.Layout(name:, version:, size:)`, and place `@shape.layout(offset:, magic:, endian:)` on each field. Document fields with `///` doc comments or explicit `@shape.field(description:)`:

```blood
namespace example

@derive(Copy, Eq, Show, shape.Layout)
@shape.Layout(name: "objshelf.blob", version: 1, size: 48)
pub struct BlobTrailer {
    @shape.layout(offset: 0, magic: "OBLOB001")
    pub magic: [u8; 8]

    @shape.field(description: "Key-independent blob identifier")
    @shape.layout(offset: 8)
    pub blob_id: [u8; 32]

    /// Total blob payload size in bytes.
    @shape.layout(offset: 40, endian: .Big)
    pub size: u64
}
```

The first eight bytes spell `OBLOB001`. The next 32 hold an identifier. The final eight encode the payload length, most significant byte first. Shape writes exactly 48 bytes.

```blood
test "guide: read a trailer and reject a damaged signature" {
    let trailer = BlobTrailer {
        magic: [79, 66, 76, 79, 66, 48, 48, 49],
        blob_id: [0; 32],
        size: 4096,
    }
    let raw = shape.encode_layout(trailer)?
    assert raw.len() == 48 && raw[46] == 16 && raw[47] == 0
    assert shape.decode_layout<BlobTrailer>(raw)? == trailer
    raw[0] = 0
    assert (try shape.decode_layout<BlobTrailer>(raw)) is .Err(.MagicMismatch { .. })
}
```

`@shape.layout(...)` accepts `offset`, `magic`, `endian` (`.Big` or `.Little`), `logical_type`, and `unit`.

## Validation guarantees and `LayoutError`

An invalid derived declaration produces a compiler diagnostic. Runtime builders, readers and writers return `shape.LayoutError`. Pass only the trailer slice to `decode_layout`. Passing an entire file that contains the trailer causes `TrailingBytes`.

| `LayoutError` variant | What it rejects |
|---|---|
| `Overlap` | Two fields claim overlapping byte spans |
| `OutOfBounds` | A field extends past `total_size` (or overflows `offset + width`) |
| `InconsistentSize` | The final field ends before `total_size` |
| `AmbiguousPadding` | Uncovered leading or interior byte gaps (declare padding explicitly) |
| `MissingEndian` | Multi-byte scalar (`u16`..`u64`, `i16`..`i64`, `f32`, `f64`) omits `endian: .Big` / `.Little` |
| `HostPaddingDependent` | Field depends on host memory layout or implicit struct padding |
| `MagicMismatch` | Magic bytes at `offset` do not match the expected sequence |
| `Truncated` | Input buffer is shorter than `total_size` |
| `TrailingBytes` | Input buffer is longer than `total_size` |
| `UnsupportedFeature` | Codec version, feature flag, or rewrite guarantee is unsupported |
| `ReservedCode` | Numeric code collides with a retired/reserved entry in `ReservedCodes` |
| `LimitExceeded` | Input or output buffer exceeds `ExtensionLimits` |
| `ReadOnlyAdapter` | Caller attempted to rewrite bytes through a `ReadOnlyInspector` |

## Runtime `LayoutSpec` builder

When a binary layout is loaded or constructed dynamically (for example, to inspect or diff a stored file format without compiling a struct), build a validated `shape.LayoutSpec` with `shape.LayoutSpec.builder`:

```blood
pub fn trailer_spec(order: shape.Endian) -> shape.LayoutSpec fails { shape.LayoutError } {
    let b = shape.LayoutSpec.builder("objshelf.blob", 1, 48)
    b.magic_str("magic", 0, "OBLOB001")
    b.fixed_bytes("blob_id", 8, 32)
    b.field("size", 40, .U64 { endian: .Some(order) })
    b.build()?
}
```

Call `spec.validate_bytes(raw)?` on a fixture to check length and magic. Use `.padding` to declare reserved bytes and `.checksum` to describe a covered range. The application supplies the checksum algorithm and verifies its value. Other builder methods include `.field_full`, `.magic` and `.feature`.

## Comparing physical layouts (`compare_layouts`)

Compare any two `LayoutSpec` values (derived or runtime-built) to detect breaking physical layout changes — size changes, field additions/removals, offset shifts, width changes, endianness flips, magic changes, kind changes, checksum range changes, and required feature changes:

```blood
test "guide: catch a byte order change even when file size stays the same" {
    let baseline = shape.layout_spec<BlobTrailer>()
    assert !shape.compare_layouts(baseline, trailer_spec(.Big)?).has_breaking()
    let diff = shape.compare_layouts(baseline, trailer_spec(.Little)?)
    assert diff.has_breaking()
}
```

`LayoutDiff` provides `is_identical()`, `has_breaking()`, `affected_fields()`, and the full `changes: Vec<LayoutChange>` list with typed `LayoutChangeKind` variants.

## Format contracts (`FormatContract`)

Use `FormatContract` when you already have a parser and want to enforce its rules in isolation. Here unknown odd tags are optional, unknown even tags are required, and packing code 7 has been retired. The same number remains valid for column types.

```blood
test "guide: skip optional fields and reject retired codes" {
    let contract = shape.FormatContract.new("table", .OddSkippableEvenRequired)
    contract.add_known_root_field(2)
    contract.reserve_code("packing", 7, "legacy packing")
    assert contract.check_root_field(2)? == .Known
    assert contract.check_root_field(3)? == .SkipOptional
    assert (try contract.check_root_field(4)) is .Err(.UnsupportedFeature { .. })
    assert (try contract.check_code("packing", 7)) is .Err(.ReservedCode { .. })
    contract.check_code("column_type", 7)?
}
```

Other `RootFieldPolicy` choices are `.RefuseAll`, `.SkipAll` and `.RangeSkippable { min_id, max_id }` for an inclusive range. To share a group of retired codes, build a `shape.ReservedCodes` namespace with `reserve` and pass it to `contract.add_namespace`.

## Public extension contract

See the [example codec and inspector](../pkg/shape/layout/extension_tests.blood) for working trait implementations. An extension receives caller-owned bytes and limits. Enforce depth within your implementation and check output size before allocating. The wrapper can check the final byte count only after your encoder returns.

| Need | API | Details |
|---|---|---|
| Bounded extension budgets | `shape.ExtensionLimits` | Defaults: `max_input_bytes: 1_048_576` (1 MiB), `max_output_bytes: 1_048_576` (1 MiB), `max_depth: 32` |
| Third-party versioned codec | `trait shape.ExtensionCodec` | Declares `ExtensionCodecMeta` (`id`, `supported_versions`, `required_features`, `preserves_unknown`). Call via `shape.ext_encode`, `shape.ext_decode` (enforces exact byte consumption), and `shape.ext_rewrite` (refuses unless `preserves_unknown: true`) |
| Read-only fixture inspection | `trait shape.ReadOnlyInspector` | Inspect bytes without write access via `shape.inspect_fixture` → `InspectionReport` (`InspectedField` spans and summaries), diff via `shape.compare_inspector_layout`, and refuse writes via `shape.rewrite_readonly` (`LayoutError.ReadOnlyAdapter`) |
| Format invariant checks | `trait shape.InvariantCheck` | Verify key ordering, checksums, or index invariants on raw bytes via `shape.run_invariant_check` or inline `shape.run_invariant_callback` → `Option<InvariantViolation>` |

---

[← Binary Wire Codec](wire-codec.md) · [README](../README.md) · [Compatibility & Versioned Models →](compatibility-and-versioning.md)
