[← Back to README](../README.md) · Previous: [Physical Binary Layouts](physical-layouts.md) · Next: [Explicit Staged Migrations](migrations.md)

# Compatibility & Versioned Models

A service raises its minimum age from 18 to 21 and adds a list of roles. Can it accept requests from old clients? Will an old editor lose the roles? Check those questions separately before a rollout.

[Set up the example workspace](../README.md#run-the-guides-from-a-checkout). Copy the Blood blocks into `guide_tests.blood` in order and run `blood test -k "guide:"`.

## Contents

- [Single-struct versioned models (`@derive(shape.Versioned)`)](#single-struct-versioned-models-deriveshapeversioned)
- [Diffing and policy checks (`shape.diff`, `shape.compat.check`)](#diffing-and-policy-checks-shapediff-shapecompatcheck)
- [Compatibility policies (`shape.compat.Policy`)](#compatibility-policies-shapecompatpolicy)
- [Finding codes (`shape.compat.FindingCode`)](#finding-codes-shapecompatfindingcode)
- [Snapshots, BLAKE3 fingerprints, and `History`](#snapshots-blake3-fingerprints-and-history)
- [Dynamic versioned models (`shape.compat.VersionedModel`)](#dynamic-versioned-models-shapecompatversionedmodel)

## Single-struct versioned models (`@derive(shape.Versioned)`)

Declare an evolving model in a single struct with `@derive(shape.Versioned)` and `@shape.Versioned(name:, version:)`:

```blood
namespace example

@derive(shape.Versioned)
@shape.Versioned(name: "accounts.user", version: 2)
pub struct User {
    @shape.Versioned(id: 1, min_len: 2)
    pub name: str

    @shape.Versioned(id: 3, min: 18)
    pub age: u8

    @shape.Versioned(name: "age", version: 2, min: 21)
    pub age_new: u8

    @shape.Versioned(id: 4, since: 2, default_empty)
    pub roles: Vec<str>
}
```

Use `User.V1` and `User.V2` as separate types. Each implements `std.Json`, `shape.Validate` and `shape.Describe`. Use `since` for a new field and `version` to change an existing field. Here `age_new` revises `age` and inherits ID `3`. JSON, errors and generated fields still use `age`. Omitting `roles` in V2 gives `[]`. Explicit `null` fails.

Put field rules on `@shape.Versioned(...)`. Use `min_len` and `max_len` for `str`, and integer `min` and `max` bounds for numeric fields. `name` sets the public key and `alias` accepts a second spelling on input. `description` overrides a `///` comment. Put `deny_unknown_fields` on the model to reject extra keys.

The derive supports versions 1–3. Blood requires three generated slots, so `User.V3` here mirrors V2. Only expose versions you have declared. For additional revisions use [runtime models](#dynamic-versioned-models-shapecompatversionedmodel) or separate `shape.Schema` types. Use separate types for custom initializers. Use `default_empty` for `str` or `Vec<str>`. Blood reports vector initializers as computed, so even a nonempty vector initializer would be treated as empty by this derive.

```blood
test "guide: choose the correct reader" {
    let v1 = shape.parse<User.V1>(r#"{"name":"Ada","age":19}"#)?
    assert v1.age == 19
    assert (try shape.parse<User.V2>(r#"{"name":"Ada","age":19}"#)).is_err()

    let v2 = shape.parse<User.V2>(r#"{"name":"Ada","age":21}"#)?
    assert v2.roles.is_empty()
}
```

## Diffing and policy checks (`shape.diff`, `shape.compat.check`)

Pass the older type first. A successful call means Shape completed the comparison. Inspect `report.passed` to decide whether the selected policy accepts the change.

```blood
test "guide: check both read directions" {
    let findings = shape.diff<User.V1, User.V2>()?
    assert !findings.is_empty()
    let report = shape.compat.check<User.V1, User.V2>()?
    assert !report.passed
    assert !report.backward        // /age min tightened from 18 to 21
    assert report.forward          // V1 readers can still read V2 payloads
    assert !report.rewrite_safe    // V1 rewrite would drop V2's roles
}
```

The default policy is `.Backward`. An old client can send age 19, so deploy a client update or keep the V1 endpoint before enforcing V2. For a bidirectional policy, compare descriptions directly.

```blood
test "guide: require both directions" {
    let old = shape.describe<User.V1>()?
    let new = shape.describe<User.V2>()?
    let report = shape.compat.check_with(old, new, .Full, .None)
    assert !report.passed
}
```

You can also diff or check already-loaded snapshots with `shape.compat.diff_snapshots(base, cand)` and `shape.compat.check_snapshots(...)`, or `shape.diff_descriptions(base_desc, cand_desc)`.

Read `passed` for the selected policy and `backward`, `forward`, `rewrite_safe`, `read_only` and `write_safe` for individual decisions. Findings marked `.Fail`, `.Conditional` or `.Unknown` block the operations and directions they apply to. A successful read can still lose data on rewrite. [Snapshots](#snapshots-blake3-fingerprints-and-history) explain what Shape can infer from a type.

## Compatibility policies (`shape.compat.Policy`)

| Policy | Guarantee checked |
|---|---|
| `.Backward` | Newer reader can read older payloads |
| `.Forward` | Older reader can read newer payloads |
| `.Full` | Both `.Backward` and `.Forward` hold |
| `.Transitive` | Backward compatibility across supplied history, including retired field ID checks |
| `.Strict` | Requires equal wire fingerprints, both read directions and passing findings |
| `.RewriteSafe` | Older reader can load, edit, and rewrite newer records without losing unknown data |
| `.ReadOnly` | Reader-side compatibility only (no rewrite/write guarantee required) |
| `.Write` | Requires both read directions and no blocking write findings |

## Finding codes (`shape.compat.FindingCode`)

Each `shape.compat.Finding` carries `code`, `operation` (`Read`, `Write`, `Validate`, `Rewrite`, `Describe`), `direction` (`Backward`, `Forward`, `Both`, `Neither`), `source_version`, `target_version`, `path`, optional `field_id`, `status` (`Pass`, `Fail`, `Conditional`, `Unknown`), and a bounded `message` (never raw user payloads):

| Category | `FindingCode` variants |
|---|---|
| Documentation | `DocChanged`, `DeprecatedChanged` |
| Names & tags | `KeyRenamed`, `TagChanged`, `RetiredIdReused`, `OrderChanged` |
| Structure & types | `FieldAdded`, `FieldAddedWithoutDefault`, `FieldRemoved`, `TypeChanged` |
| Rules, transforms & defaults | `RuleTightened`, `RuleRelaxed`, `NormalizationChanged`, `DefaultChanged`, `UnknownTransform` |
| Rewrites, features & history | `RewriteWouldLoseData`, `UnsupportedFeature`, `MissingHistory`, `ConflictingDefinition` |

## Snapshots, BLAKE3 fingerprints, and `History`

Capture durable schema snapshots as JSON, compute stable wire fingerprints, and register release history to catch conflicting definitions or retired tag reuse across versions:

```blood
test "guide: reload a released snapshot" {
    let snap = shape.compat.Snapshot.from_type<User.V1>()?
    let fp = shape.compat.wire_fingerprint(snap)
    assert fp.starts_with("blake3:")
    let saved = snap.to_json()

    let history = shape.compat.History.new()
    history.register(shape.compat.Snapshot.from_json(saved)?)?
    let candidate = shape.compat.Snapshot.from_type<User.V2>()?
    let report = shape.compat.check_snapshots(snap, candidate, .Transitive, .Some(history))
    assert !report.passed
}
```

- Construct snapshots with `Snapshot.from_type<T>()?`, `Snapshot.from_schema<T>()?`, `Snapshot.from_description(desc)`, or `Snapshot.from_json(raw)?`.
- `shape.compat.wire_fingerprint(snap)` returns `"blake3:<hex>"` computed strictly over decoding-relevant facts. Editing `///` comments, `description`, `title`, `examples`, or `deprecated` produces the exact same fingerprint.
- `History.register` (and `register_description` / `register_json`) refuses conflicting definitions for the same `(model_name, model_version)`.
- `history.retired_ids(model_name, candidate_version)` lists retired IDs. A `.Transitive` check uses the history to report `RetiredIdReused`. Save each released snapshot yourself and load it into the in-memory history before comparing.

**What a comparison can see.** `check` works from descriptions. For `shape.Schema` types, `Snapshot.from_schema<T>()?` also captures root field revision metadata and the presence of custom field checks and transforms. It cannot infer behavior inside callbacks or every normalization step. When introducing trimming, record the ordered steps on the snapshot with `.with_field_normalizations("name", [.Trim])`. Track callback changes with `.with_field_custom_transform` or `.with_model_transform` and compare the enriched snapshots with `check_snapshots`. Keep real old payloads in your tests as well.

## Dynamic versioned models (`shape.compat.VersionedModel`)

When schema versions are constructed at runtime rather than compiled into a Blood struct, use `shape.compat.VersionedModel` and `shape.compat.VersionedField`:

```blood
test "guide: choose a version at runtime" {
    let model = shape.compat.VersionedModel.new("accounts.user", 2)
        .field(shape.compat.VersionedField.str("name").id(1).min_len(2))
        .field(shape.compat.VersionedField.u8("age").id(3).min(18))
        .field(shape.compat.VersionedField.u8("age_v2").name("age").version(2).min(21))
        .field(shape.compat.VersionedField.list("roles", .Str).id(4).since(2).default_empty())

    let v1_desc = model.describe_version(1)?
    let v2_snap = model.snapshot_version(2)?
    assert v2_snap.model_version == 2
    assert v1_desc.is_valid_json(r#"{"name":"Ada","age":19}"#)
    assert model.is_valid_json(1, r#"{"name":"Ada","age":19}"#)
    assert !model.is_valid_json(2, r#"{"name":"Ada","age":19}"#)
}
```

---

[← Physical Binary Layouts](physical-layouts.md) · [README](../README.md) · [Explicit Staged Migrations →](migrations.md)
