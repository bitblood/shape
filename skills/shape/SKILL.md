---
name: shape
description: Check data in Blood with the shape package. Use when code imports shape, reads JSON or binary wire/layout data, checks schema compatibility or staged migrations, or needs validated HTTP requests, MCP tools, command-line arguments, config settings, JSON-RPC methods, gRPC handlers or a JSON Schema.
---

# Use shape

Targets Blood `0.0.29` and Shape (`@shape.str`, `@shape.num`, `@shape.dec`, `@shape.list`, binary wire codecs, physical layouts, compatibility checks, staged migrations, and all six adapters). Migrating from `v0.4.0`? Rename `@shape.number` → `@shape.num` and `@shape.decimal` → `@shape.dec`.

Put rules on the struct. Use `shape.parse` to decode, normalize and validate incoming JSON.

```blood
@derive(shape.Schema)
pub struct User {
    @shape.str(min_len: 2)
    pub name: str
    @shape.num(min: 18)
    pub age: u8
}

test "read a user" {
    assert shape.parse<User>(r#"{"name":"Ada","age":36}"#)?.age == 36
    assert (try shape.parse<User>(r#"{"name":"A","age":36}"#)) is .Err(_)
}
```

## Documentation & Guides

Read the matching guide before guessing an API or capability grant:

| Topic | Local Guide | GitHub |
|---|---|---|
| Overview, quick start & capabilities | [README](../../README.md) | [README.md](https://github.com/bitblood/shape/blob/main/README.md) |
| Schemas, rules, formats, transforms & JSON Schema | [Schemas and validation](../../docs/schemas-and-validation.md) | [docs/schemas-and-validation.md](https://github.com/bitblood/shape/blob/main/docs/schemas-and-validation.md) |
| Tagged binary wire, `Record<T>` & compact mode | [Wire codec](../../docs/wire-codec.md) | [docs/wire-codec.md](https://github.com/bitblood/shape/blob/main/docs/wire-codec.md) |
| Fixed-offset layouts, `LayoutSpec` & extensions | [Physical layouts](../../docs/physical-layouts.md) | [docs/physical-layouts.md](https://github.com/bitblood/shape/blob/main/docs/physical-layouts.md) |
| `shape.diff`, policies, `Snapshot`, `History` & `Versioned` | [Compatibility and versioning](../../docs/compatibility-and-versioning.md) | [docs/compatibility-and-versioning.md](https://github.com/bitblood/shape/blob/main/docs/compatibility-and-versioning.md) |
| Staged migration plans, checkpoints & `Host` CAS | [Explicit staged migrations](../../docs/migrations.md) | [docs/migrations.md](https://github.com/bitblood/shape/blob/main/docs/migrations.md) |
| HTTP, MCP, gRPC, CLI, Config & JSON-RPC adapters | [Protocol & app adapters](../../docs/adapters.md) | [docs/adapters.md](https://github.com/bitblood/shape/blob/main/docs/adapters.md) |

## Look it up, do not guess

- With tag `v0.4.2`, read `https://raw.githubusercontent.com/bitblood/shape/v0.4.2/README.md`. All six adapters (including `shape.mcp`) target Blood `0.0.29`.
- In the checkout, start with [README](../../README.md) ([GitHub](https://github.com/bitblood/shape/blob/main/README.md)). Run `mise run test-docs` to compile and run the README and guide examples against the local source.
- **Exact names:** `blood map --sig 'shape.*'` and `blood show --docs shape.parse`.
- **Permissions.** `shape` (`pkg/shape`) and `shape.jsonrpc` (`pkg/shape/jsonrpc`) need none (`caps: []`). Install `shape.cli` (`pkg/shape/cli`) with `--caps Env,Stdio`, `shape.config` (`pkg/shape/config`, plus `config`) with `--caps Env,Fs`, `shape.mcp` (`pkg/shape/mcp`) with `--caps Stdio`, and `shape.http` (`pkg/shape/http`) / `shape.grpc` (`pkg/shape/grpc`) with `--caps Clock,Fs,Net,Process,Random,Scheduler` and the grants shown in [Protocol & app adapters](../../docs/adapters.md). Keep all Shape packages on the same revision.

## Derives at a glance

| Derive | Implements | Guide |
|---|---|---|
| `@derive(shape.Schema)` | `std.Json`, `shape.Validate`, `shape.Describe` + all rule annotations | [Schemas and validation](../../docs/schemas-and-validation.md) |
| `@derive(shape.Validator)` | `shape.Validate` + rule annotations (no `std.Json` or `shape.Describe`) | [Narrow derives](../../docs/schemas-and-validation.md#narrow-derives) |
| `@derive(shape.Descriptor)` | `shape.Describe` + rule annotations (no `std.Json` or `shape.Validate`) | [Narrow derives](../../docs/schemas-and-validation.md#narrow-derives) |
| `@derive(shape.Codec)` | Tagged binary wire codec, `shape.Record<T>`, and verified compact mode | [Wire codec](../../docs/wire-codec.md) |
| `@derive(shape.Layout)` | Fixed-offset physical binary layouts and `shape.layout_spec<T>()` | [Physical layouts](../../docs/physical-layouts.md) |
| `@derive(shape.Versioned)` | Single-struct multi-version models (`{T}.V1`..`{T}.V3`) | [Compatibility and versioning](../../docs/compatibility-and-versioning.md#single-struct-versioned-models-deriveshapeversioned) |

Combine narrow derives freely (`@derive(shape.Validator, shape.Descriptor)`) or pair them with `@derive(shape.Codec)`. Derive marker traits and validated invariant structs (such as `shape.Record<T>` and `shape.LayoutSpec`) are `@sealed` — use `@derive(...)` and Shape's constructors/builders rather than hand-implementing or constructing them directly. Construct limits and options structs directly with field defaults (`shape.Limits {}`, `shape.WireLimits {}`, `shape.WireOptions {}`, `shape.ExtensionLimits {}`, `shape.migrate.Limits {}`, `shape.migrate.Options {}`) instead of `.default()`.

## String rules, format types, and historical defaults

Full reference: [Schemas and validation](../../docs/schemas-and-validation.md) ([GitHub](https://github.com/bitblood/shape/blob/main/docs/schemas-and-validation.md)).

- **`@shape.str` validation rules (10):** `min_len` (`.MinLen`), `max_len` (`.MaxLen`), `starts_with` (`.StartsWith`), `ends_with` (`.EndsWith`), `contains` (`.Contains`), `not_blank` (`.NotBlank`), `ascii` (`.Ascii`), `alphanumeric` (`.Alphanumeric`), `lowercase` (`.Lowercase`), `uppercase` (`.Uppercase`).
- **`@shape.str` normalizers (4):** `trim`, `to_lower`, `to_upper`, `nfc` (Unicode NFC). Trimming and case changes use ASCII; `nfc` skips pure ASCII without allocating. Already clean text needs no allocation. Pick one case conversion. These work on `str`, built-in format types, `Option<T>`, `std.FieldPatch<T>`, `Vec<T>`, and `Map<str, T>`.
- **Built-in format types in `shape.*` (20):** `Email` (`email`), `Uuid` (`uuid`), `Ulid` (`ulid`), `Uri` (`uri`), `Url` (`url`), `Slug` (`slug`), `Date` (`date`), `Time` (`time`), `DateTime` (`date-time`), `Duration` (`duration`), `Ipv4` (`ipv4`), `Ipv6` (`ipv6`), `Ip` (`ip`), `Cidr` (`cidr`), `Hostname` (`hostname`), `Phone` (`e164`), `Semver` (`semver`), `Hex` (`hex`), `Base64` (`base64`), `HexColor` (`hex-color`). Each has a `shape.is_valid_*` function, `shape.TypeRef.*` / `shape.Field.*` builders, and `cli.Value` support.
- **Historical defaults:** pin what an absent field meant in older records independently of new-object defaults. On structs, use `@shape.field(since: 2, historical_empty)`. On dynamic models, use `shape.Field.default_empty()` (rejects explicit `null`) or `.historical_default(shape.HistoricalDefault.EmptyList)`. Inspect with `desc.effective_historical_default(type_id, field)` and guard conversion with `desc.require_historical_default(type_id, field)?` (fails on `.Unknown` computed initializers).

## Normalize and transform

Full reference: [Normalize and transform](../../docs/schemas-and-validation.md#normalize-and-transform).

On a struct field, use `@shape.field(transform: my_fn)` with a function that takes the field by `mut`. A `@shape.Schema(transform: my_fn)` on a struct or enum takes the whole model. To normalize a field inside an enum variant, wrap it in a struct.

```blood
@derive(shape.Schema)
pub struct SignUp {
    @shape.str(trim, to_lower)
    @shape.field(transform: strip_trailing_dot, check: is_allowed_domain, message: "Domain not allowed")
    pub email: shape.Email
}

pub fn strip_trailing_dot(mut email: shape.Email) {
    if (try email.value.strip_suffix(".")) is .Ok(shorter) { email.value = shorter }
}

pub fn is_allowed_domain(email: shape.Email) -> bool {
    !email.value.ends_with("@blocked.test")
}

test "normalize before checking" {
    let raw = SignUp { email: shape.Email { value: "  Ada@Example.COM. " } }
    let clean = shape.clean(move raw)?
    assert clean.email.value == "ada@example.com"
}
```

- For each field, Shape normalizes children, trims text, changes ASCII case, normalizes Unicode NFC and runs the field transform. The model transform runs after the fields and before validation.
- `shape.parse`, `shape.config.load` / `decode`, `shape.grpc.clean` / `handle_unary` / `dispatch_unary`, and generated HTTP, MCP, CLI and JSON-RPC handlers normalize automatically. In memory, `value.validate()` and `shape.is_valid(value)` only check. Use `shape.normalize(mut value)` to mutate in place.
- `Description.validate_json` checks the supplied JSON without transforms. JSON Schema omits transforms, custom checks and text predicates such as `contains`.
- `alphanumeric` accepts ASCII letters and digits. Case rules reject the opposite ASCII case. Use `not_blank` to reject empty or whitespace-only text.

## Binary wire codec

Full reference: [Wire codec](../../docs/wire-codec.md) ([GitHub](https://github.com/bitblood/shape/blob/main/docs/wire-codec.md)).

- **Tagged binary wire (`@derive(shape.Codec)`):** annotate types with `@shape.Codec(name:, version:, field_case:, numeric_only:, key:)` and optional `@shape.field(id: 1)`. Encode/decode with `shape.encode(val)?` / `shape.decode<T>(bytes)?`, passing an optional `shape.WireOptions {}` (whose `limits` defaults to `shape.WireLimits {}`: 8 MiB input/output, depth 64, 65,536 items, 1 MiB unknown bytes, 512 B path).
- **Unknown fields (`shape.Record<T>`):** use `shape.decode_record<T>(bytes)?` and `shape.encode_record(rec)?` (each accepting an optional `shape.WireOptions {}`) to edit messages written by newer versions without dropping unknown fields. For editable `Vec<Item>` fields use `@shape.Codec(key: "id")` on `Item` and keep the key unique and stable. Ambiguous changes and unknown data in unsupported positions (such as map values or enum payloads) produce `WireError.RewriteRefused` — keep the original bytes, because plain decode and re-encode loses data.
- **Verified compact mode:** pair `shape.encode_compact(val)?` with the writer's `shape.compact_descriptor<T>()`. Pass that descriptor to `shape.decode_compact<Reader>(bytes, writer)?` to check field order, names, IDs, wire types and nested layouts. Generating both descriptors from `Reader` hides schema drift.

## Physical binary layouts

Full reference: [Physical layouts](../../docs/physical-layouts.md) ([GitHub](https://github.com/bitblood/shape/blob/main/docs/physical-layouts.md)).

- **Fixed-offset structs (`@derive(shape.Layout)`):** annotate structs with `@shape.Layout(name:, version:, size:)` and fields with `@shape.layout(offset:, magic:, endian: .Big / .Little, logical_type:, unit:)` plus `///` or `@shape.field(description:)`. Use `shape.layout_spec<T>()`, `shape.encode_layout<T>(val)?`, and `shape.decode_layout<T>(bytes)?`. Rejects overlaps, gaps (`AmbiguousPadding`), missing endianness, bad magic, truncation, and trailing bytes (`shape.LayoutError`).
- **Runtime `LayoutSpec` & `compare_layouts`:** build dynamic layouts with `shape.LayoutSpec.builder(name, version, size)` (`.magic_str`, `.fixed_bytes`, `.field`, `.padding`, `.checksum`, `.build()?`), check buffers with `spec.validate_bytes(raw)?`, and detect breaking physical changes with `shape.compare_layouts(base, cand)` (`LayoutDiff`: `is_identical()`, `has_breaking()`, `affected_fields()`, `changes`).
- **Format contracts & extensions:** `shape.FormatContract` (`RootFieldPolicy`: `.OddSkippableEvenRequired`, `.RefuseAll`, `.SkipAll`, `.RangeSkippable`; `ReservedCodes`), `shape.ExtensionCodec` (`ext_encode`, `ext_decode`, `ext_rewrite` requiring `preserves_unknown: true`, `ExtensionLimits`), `shape.ReadOnlyInspector` (`inspect_fixture`, `compare_inspector_layout`, `rewrite_readonly`), and `shape.InvariantCheck`.

## Compatibility and versioned models

Full reference: [Compatibility and versioning](../../docs/compatibility-and-versioning.md) ([GitHub](https://github.com/bitblood/shape/blob/main/docs/compatibility-and-versioning.md)).

- **Diff & policy checks:** `shape.diff<V1, V2>()?` returns `Vec<shape.compat.Finding>`. `shape.compat.check<V1, V2>()?` (default `.Backward`), `shape.compat.check_with(d1, d2, policy, history)`, and `shape.compat.check_snapshots(s1, s2, policy, history)` evaluate `.Backward`, `.Forward`, `.Full`, `.Transitive`, `.Strict`, `.RewriteSafe`, `.ReadOnly`, and `.Write` (`Report`: `passed`, `backward`, `forward`, `rewrite_safe`, `read_only`, `write_safe`, `findings`).
- **Snapshots & history:** `shape.compat.Snapshot.from_type<T>()?` / `from_schema<T>()?` / `from_description(d)` / `from_json(raw)?`, `snap.to_json()`, `shape.compat.wire_fingerprint(snap)` (BLAKE3 over decoding-relevant facts only — doc and `deprecated` edits keep the same fingerprint), and `shape.compat.History` (`register`, `retired_ids` catches retired tag reuse and conflicting definitions).
- **Versioned models:** `@derive(shape.Versioned)` and `@shape.Versioned(name:, version:)` generate `{T}.V1` through `{T}.V3` (higher slots mirror the latest declared revision). Use `@shape.Versioned` on fields, `since` for additions, `name` + `version` for a revision that inherits the previous ID, and `default_empty` for empty `str` or `Vec<str>` defaults. Use separate schemas for nonempty vector defaults. The runtime alternative is `shape.compat.VersionedModel` / `VersionedField`.
- **Comparison limits:** `check` uses descriptions. Record normalization steps on snapshots with `with_field_normalizations` and callback changes with `with_field_custom_transform` or `with_model_transform`, then compare with `check_snapshots` and test representative old payloads.

## Explicit staged migrations

Full reference: [Explicit staged migrations](../../docs/migrations.md) ([GitHub](https://github.com/bitblood/shape/blob/main/docs/migrations.md)).

- **Plans & routes (`shape.migrate.Plan`):** declare edges with `step`, `lossy_step`, and `downgrade`. `resolve(from, to)` requires a unique route; `resolve_with(from, to, preference)` chooses via `.Shortest`, `.PreferDirect`, or `.PreferStepwise`; `resolve_checked(from, to, preference, policy, limits)` enforces `limits.max_steps` (e.g. `shape.migrate.Limits {}`) and `.Strict` vs `.AllowDocumentedLoss`. Preview and staging default to `.Strict` (`shape.migrate.Options {}`).
- **Conversion, preview & checkpointed staging:** `convert_one`, `preview`, and `stage` run the same sequence: decode -> historical defaults -> convert (`Converted.exact` / `Converted.lossy`) -> normalize once -> validate. Bind a batch job with `shape.migrate.Binding.from_route(route, source_rev, output_id)`. Commit each batch with its `Checkpoint`; resume by passing `.Some(checkpoint)` with the full original ordered input.
- **Verification & atomic `Host` publication:** implement `shape.migrate.Host` (`current_revision`, `inspect_published`, `stage_write`, `reopen_verify`, `publish_if_current`, `discard_staged`). Pack frames with `pack_staged_frames`, stage with `stage_output`, reopen with `verify_staged_output` or `verify_staged_manifest` (using a decoder that skips normalization), then publish atomically with `publish_staged`. Start fresh on `SourceChanged`, retry `publish_staged` with the same `PublishUncertain` handle after `PublishFailed`, and call `abort_staged` on cancel.

## Protocol & app adapters

Full reference: [Protocol & app adapters](../../docs/adapters.md) ([GitHub](https://github.com/bitblood/shape/blob/main/docs/adapters.md)).

- **HTTP (`shape.http`):** derive `shape.http.Api` on a service alongside `@http.get` / `@http.post` (see [HTTP](../../docs/adapters.md#http-shapehttp)). Shape validation failures return `422` (`shape.http.ValidationError`) before the handler runs; transport limits return `413` first; checked JSON is capped at 8 MiB. `{T}.Http.openapi()?` publishes typed success response schemas (`application/json` component refs, `text/plain`, `application/octet-stream`, `204` empty, collision-free across mounted versions). Typed JSON responses (`T` and `http.With<T>`) are validated read-only before committing and return a safe `500` without leaking invalid payloads.
- **MCP (`shape.mcp`):** derive `shape.mcp.Tools` on a service, provide your layer plus `{T}.Mcp.App`, and call `shape.mcp.serve(name, version)` (see [MCP](../../docs/adapters.md#mcp-shapemcp)). `@shape.mcp.tool(output_schema: true)` publishes the return type's JSON Schema as `outputSchema`, automatically validates the return value read-only against its Shape rules, and emits `structuredContent` (objects, arrays, numbers, booleans, and explicit `null` for `Option<T>.None`) with a compact JSON text fallback across MCP protocol revisions (`2025-06-18`, `2025-11-25`, `2026-07-28`); `validate_output: false` cannot be combined with `output_schema: true`. Use `validate_output: true` alone to validate outputs without publishing `outputSchema`.
- **gRPC (`shape.grpc`):** use `handle_unary` / `handle_unary_checked` / `dispatch_unary` / `dispatch_unary_checked` / `UnaryServer` to normalize and validate requests (`InvalidArgument`) and responses (`Internal`), `to_status` / `from_status` / `issues_from_status` for typed `grpc.Status.Details` (`google.rpc.BadRequest` + lossless Shape status details, capped at 64 KiB), `check_with` / `decode_and_check_with` for generated Protobuf types, and `StreamValidator` / `ValidatedSink` / `ValidatedDecoder` for server, client, and bidirectional streams with indexed `/<index>/...` paths preserving delivered prefixes before late `InvalidArgument` / `Internal` termination (see [gRPC](../../docs/adapters.md#grpc-shapegrpc)).
- **Command line (`shape.cli`):** for a struct, use `@derive(shape.cli.Args, shape.Schema)` with `@cli.Command` annotations; for a service, use `@derive(shape.cli.App)`, provide `{T}.Cli.App` alongside your layer, and call `shape.cli.run("app", "1.0.0")` (see [Command line](../../docs/adapters.md#command-line-shapecli)). Nested structs contribute their fields to the same command; keep Blood field names and flag spellings unique, annotate custom `cli.Value` structs with `@cli.Command(long: "id")`, and put repeated positional arguments last.
- **Config (`shape.config`):** derive `shape.config.Model` alongside `shape.Schema` and call `shape.config.load<T>(move loader)` or `shape.config.decode<T>(snapshot)` (see [Config](../../docs/adapters.md#config-shapeconfig)). `Error.Validation` pairs each `shape.Issue` with its winning `config.Origin` across `@config.Config(key: ..., env: ...)` aliases and Shape renames. Use `shape.config.Text<shape.Url>` for format types, `shape.config.Json<T>` for JSON values, and `shape.config.Secret` for `<REDACTED>` secrets.
- **JSON-RPC (`shape.jsonrpc`):** derive `shape.jsonrpc.Methods` on a service, provide your layer plus `{T}.JsonRpc.App`, and call `shape.jsonrpc.handle_str` / `handle_bytes` / `handle_into` (see [JSON-RPC](../../docs/adapters.md#json-rpc-shapejsonrpc)). One struct parameter takes the whole `params` object; multiple parameters bind by name. Invalid input returns `-32602` with `shape.Error` in `data` before the method runs. Implement `shape.jsonrpc.RpcError` for custom errors.

## Mistakes the compiler does not report

- **Reading with `std.json.decode`** skips every rule. Use `shape.parse`. For writing, `std.json.encode` is right.
- **Creating a struct** checks nothing. Call `validate()` (or `shape.is_valid(value)` for yes or no), or `shape.clean(move value)` when you also want normalizers and `transform:` to run.

So test one good and one bad value for every rule you add. Run `blood check` too: `blood test` alone can pass while a wrong rule, such as `@shape.num` on a `str`, is left out.

## Also easy to get wrong

- Limits of `@shape.dec` are text: `min: "0.01"`. A bare `0.01` ends in "construct: malformed".
- `"36"` is not a number, and unknown JSON keys are ignored. Refuse them with `@shape.Schema(deny_unknown_fields)`.
- Decide on `issue.code`, show `issue.message`. Messages can change.
- A JSON Schema does not include your own `check:` functions. Read what an AI model returns with `shape.parse`.
- An MCP server talks over standard output. Print your own messages with `eprintln`, never `println`.
