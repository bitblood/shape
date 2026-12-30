[← Back to README](../README.md) · Previous: [Compatibility & Versioned Models](compatibility-and-versioning.md) · Next: [Protocol & App Adapters](adapters.md)

# Explicit Staged Migrations

Use a migration when reading an old value requires a decision, such as splitting a name, choosing a historical default or dropping a field. Shape checks the route and validates the result. Your application supplies the conversion functions and controls storage.

[Set up the example workspace](../README.md#run-the-guides-from-a-checkout). Copy the Blood blocks into `guide_tests.blood` in order and run `blood test -k "guide:"`. The examples use in-memory records.

## Contents

- [Declaring migration graphs (`shape.migrate.Plan`)](#declaring-migration-graphs-shapemigrateplan)
- [Route resolution and refusal rules](#route-resolution-and-refusal-rules)
- [Unified conversion order](#unified-conversion-order)
- [On-read conversion and read-only preview](#on-read-conversion-and-read-only-preview)
- [Checkpointed batch staging (`Binding` & `Checkpoint`)](#checkpointed-batch-staging-binding--checkpoint)
- [Reopen verification and atomic `Host` CAS publication](#reopen-verification-and-atomic-host-cas-publication)
- [Typed `shape.migrate.Error` diagnostics](#typed-shapemigrateerror-diagnostics)

## Declaring migration graphs (`shape.migrate.Plan`)

Declare upgrade and downgrade edges explicitly with `shape.migrate.Plan`. Downgrades live in a separate graph so they are never silently invented from upgrade steps:

```blood
namespace example

test "guide: refuse a conversion that drops notes" {
    let plan = shape.migrate.Plan.new("accounts.user")
        .step(1, 2, "add_roles")
        .lossy_step(2, 3, "drop_notes", "legacy notes dropped")
    let route = plan.resolve(1, 3)?
    assert route.is_lossy && route.step_count() == 2
    let strict = try plan.resolve_checked(1, 3, .None, .Strict, shape.migrate.Limits.default())
    assert strict is .Err(.ConversionFailed { .. })
}
```

Use these builders to describe the route. Step names are labels. Your converter performs the work for the entire route, including any intermediate steps.

- `Plan.new(model_name)` — start a graph for one model family.
- `.version(ver)` / `.snapshot(snap)` — declare known versions (and verify `snap.model_name` matches `model_name`).
- `.step(from, to, name)` — add a lossless upgrade step.
- `.lossy_step(from, to, name, loss_note)` — add a documented lossy upgrade step.
- `.downgrade(from, to, name, loss_note)` — add an explicit downgrade edge in the separate downgrade graph.

## Route resolution and refusal rules

Resolve routes deterministically before touching any records:

- **`plan.resolve(from, to)?`** — requires exactly one route. If both 1 → 3 and 1 → 2 → 3 exist, this fails with `AmbiguousRoute`.
- **`plan.resolve_with(from, to, preference)?`** — selects among multiple valid routes using `shape.migrate.RoutePreference`:
  - `.Shortest` — choose the unique route with fewest steps; reject ties as `Error.AmbiguousRoute`.
  - `.PreferDirect` — choose a single-step direct edge `from -> to` if present, otherwise fall back to `.Shortest`.
  - `.PreferStepwise` — choose the longest route and reject ties.
- **`plan.resolve_checked(from, to, preference, policy, limits)?`** — takes `.None` or a preference such as `.Some(.Shortest)`. It enforces `limits.max_steps` and the requested loss policy.
  - `.Strict` — rejects any lossy upgrade or downgrade route up front before processing any record.
  - `.AllowDocumentedLoss` — permits routes with documented loss notes and counts records flagged by the converter as lossy.

`resolve` and `resolve_with` allow documented loss when choosing a route. Execution defaults to `.Strict`. To allow documented loss, set `options.policy = .AllowDocumentedLoss` for preview and staging too.

Graph validation refuses cycles (`CycleDetected`), duplicate edges (`DuplicateEdge`), ambiguous tied routes (`AmbiguousRoute`), unreachable versions (`MissingStep` / `UnknownVersion`), cross-family snapshots (`WrongFamily`), and unpermitted downgrades (`UnsupportedDowngrade`).

## Unified conversion order

Every execution path — on-read (`convert_one`), read-only preview (`preview`), and batch staging (`stage`) — runs the exact same sequence per record:

1. **Decode** under the source schema contract (`decode_json_source` or `decode_wire_source`, or a caller decoder).
2. **Resolve historical defaults** (see [Historical defaults](schemas-and-validation.md#historical-defaults-historicaldefault)).
3. **Convert** source to target, returning `shape.migrate.Converted.exact(move value)` or `Converted.lossy(move value, path, code, note)`.
4. **Normalize** the target value once.
5. **Validate** the target value against its Shape rules.

## On-read conversion and read-only preview

For one value, `convert_one` takes the raw payload. For a collection, wrap each payload in an `Input`. Here both names decode, but the second becomes empty after trimming. The preview reports the offending position and field without writing either record.

```blood
@derive(std.Json)
pub struct OldContact { pub name: str }

@derive(shape.Schema)
pub struct Contact {
    @shape.str(trim, min_len: 1)
    pub name: str
}

pub fn upgrade(old: OldContact) -> Result<shape.migrate.Converted<Contact>, shape.migrate.Error> {
    .Ok(shape.migrate.Converted.exact(Contact { name: old.name.clone() }))
}

test "guide: preview checks the cleaned target" {
    let route = shape.migrate.Plan.new("contact").step(1, 2, "trim_name").resolve(1, 2)?
    let opts = shape.migrate.Options.default()
    let inputs = [
        shape.migrate.Input.from_str(0, r#"{"name":" Ada "}"#),
        shape.migrate.Input.from_str(1, r#"{"name":"   "}"#),
    ]
    let report = shape.migrate.preview(
        route, inputs, opts,
        { raw => shape.migrate.decode_json_source<OldContact>(raw, opts.limits) },
        { mut _ => .Ok(()) },
        upgrade,
    )?
    assert report.scanned == 2 && report.convertible == 1 && report.failed == 1
    assert report.samples[0].position == 1 && report.samples[0].path == "/name"
    assert !report.can_publish()
}
```

The second callback does nothing because the old contact has no missing fields to resolve. If a field did change defaults, restore its historical meaning there. Keep callbacks free of storage writes. Preview runs the same user code as staging.

Use `options.sample_only = true` to inspect at most one batch. `report.can_publish()` requires a complete scan with no failures and no loss under strict policy. It does not publish anything. If `samples_truncated` is true, use the counts for totals.

## Checkpointed batch staging (`Binding` & `Checkpoint`)

Once the data passes preview, bind the job to a fixed source snapshot and a fresh output ID. This test captures one batch in memory. In a storage-backed application, commit the batch and the supplied checkpoint together before returning `.Ok(())`.

```blood
test "guide: stage a cleaned contact" {
    let route = shape.migrate.Plan.new("contact").step(1, 2, "trim_name").resolve(1, 2)?
    let binding = shape.migrate.Binding.from_route(route, "snapshot-7", "output-8")
    let opts = shape.migrate.Options.default()
    let inputs = [shape.migrate.Input.from_str(0, r#"{"name":" Ada "}"#)]
    let names: Vec<str> = []
    let summary = shape.migrate.stage(
        binding, inputs, .None, opts,
        { _ => false },
        { raw => shape.migrate.decode_json_source<OldContact>(raw, opts.limits) },
        { mut _ => .Ok(()) },
        upgrade,
        { batch, cp => {
            assert cp.last_position == 1
            for record in batch { names.push(record.value.name.clone()) }
            .Ok(())
        } },
    )?
    assert names == ["Ada"] && summary.total_written == 1
}
```

- The first callback checks cancellation between batches. Returning `true` stops with `Cancelled`. Earlier committed batches remain staged.
- On resume, pass `.Some(checkpoint)` instead of `.None` and provide the **full original input in the same order**. `last_position` is the next slice index, independent of the diagnostic `Input.position`.
- Persist the checkpoint with `std.json.encode(cp)`. A changed snapshot, route, target version, converter revision, output ID or inconsistent count causes `CheckpointMismatch`. Bump the converter revision when the conversion logic changes.
- The batch limits apply to work within a batch. The caller owns the input slice and any additional memory retained by callbacks.

### Default `shape.migrate.Limits`

| Field | Default | Meaning |
|---|---|---|
| `max_batch_bytes` | `4_194_304` (4 MiB) | Maximum input bytes per staged batch |
| `max_batch_records` | `1_024` | Maximum records per staged batch |
| `max_issue_samples` | `32` | Maximum diagnostic samples retained in reports |
| `max_steps` | `16` | Maximum conversion hops allowed in a route |
| `max_path_bytes` | `512` | Maximum diagnostic path byte length |
| `max_message_bytes` | `256` | Maximum diagnostic message/identifier byte length |

## Reopen verification and atomic `Host` CAS publication

The host owns storage. Implement `shape.migrate.Host` so it can publish with compare-and-swap (CAS). That means checking the active revision and replacing it as one atomic operation. If your store cannot do this, stop after verification.

| `Host` method | Responsibility |
|---|---|
| `current_revision(host)` | Return the currently published revision ID (e.g. `"R1"`), if any |
| `inspect_published(host)` | Return the `output_id` of the currently published revision for lost-ack recovery |
| `stage_write(mut host, output_id, payload)` | Write provisional bytes kept invisible to active readers |
| `reopen_verify(host, output_id, expected_digest)` | Independently reopen durably staged bytes and check the BLAKE3 digest |
| `publish_if_current(mut host, expected_rev, output_id)` | Atomically swap the active revision only if it still equals `expected_rev` |
| `discard_staged(mut host, output_id)` | Clean up an unpublished staged output on abort or conflict |

### Publish only after verification

1. **Stage bytes.** For a batch, encode the target records, then call `shape.migrate.pack_staged_frames(records, limits)?`. Pass the resulting bytes to `shape.migrate.stage_output(mut host, binding, expected_source_rev, payload, record_count)?`. Both packing and unpacking limit the number of records and the sum of payload sizes. Four-byte length prefixes are separate.
2. **Reopen the stored data.** Call `shape.migrate.verify_staged_output(host, move staged, expected_values, options, decode_target, check_invariants)?` and keep the returned verified output. Use a decoder that skips normalization so transforms run only once. For multiple files, stage an encoded `FileSetManifest` and use `verify_staged_manifest` with a callback that checks each referenced file. The manifest’s model name, schema version and output ID must match the staging job. Decoding rejects a combined record count above `u64.MAX`. For a manually constructed manifest, `total_records()` caps the displayed count at that maximum.
3. **Publish atomically.** Call `shape.migrate.publish_staged(mut host, mut verified)?`. The host must compare the expected source revision and swap the active revision in one operation. Use a unique output ID for every job.

| Outcome | What to do |
|---|---|
| Success | Keep `new_revision`. A true `resolved_via_inspect` means inspection confirmed a prior commit. |
| `SourceChanged` | Another writer won. Shape discards the provisional output. Start a fresh run against the new source. |
| `PublishFailed` | Keep the `PublishUncertain` handle. Retry `publish_staged` with that handle so it inspects the active output before another swap. If the ID matches but the revision is unavailable, the result stays uncertain. |
| Cancel before publication | Call `abort_staged(mut host, mut staged)` to discard staged or verified output. It leaves published and uncertain handles alone. |

For a complete in-memory host, including lost acknowledgements and competing writers, see the [publication tests](../pkg/shape/migrate/rewrite_tests.blood).

## Typed `shape.migrate.Error` diagnostics

Keep user data out of callback errors, loss notes and record IDs. Shape includes these diagnostics in reports.

- **Plan & route errors:** `WrongFamily`, `UnknownVersion`, `MissingStep`, `DuplicateEdge`, `CycleDetected`, `AmbiguousRoute`, `UnsupportedDowngrade`
- **Conversion & budget errors:** `ConversionFailed`, `ValidationFailed`, `LimitExceeded`
- **Staging, verification & CAS errors:** `CheckpointMismatch`, `Cancelled`, `SourceChanged`, `VerificationFailed`, `PublishFailed`

---

[← Compatibility & Versioned Models](compatibility-and-versioning.md) · [README](../README.md) · [Protocol & App Adapters →](adapters.md)
