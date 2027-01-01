[← Back to README](../README.md) · Next: [Binary Wire Codec](wire-codec.md) · [Compatibility & Versioned Models](compatibility-and-versioning.md) · [Adapters](adapters.md)

# Schemas, Validation & JSON Schema

Start with a value you already have, then use the same type to read JSON or generate a schema. The operation you choose determines when cleanup and checks run.

| Starting point | Call | Result |
|---|---|---|
| Raw JSON | `shape.parse<User>(raw)?` | Decode, normalize and validate. Returns a cleaned `User`. |
| A value you want to keep unchanged | `user.validate()?` | Collect issues without modifying the value. |
| A value you can give up | `shape.clean(move user)?` | Normalize and validate. Returns the cleaned value. |
| A value to edit in place | `shape.normalize(mut user)` | Apply transforms. Call `validate()` separately. |
| A value to send | `std.json.encode(user)` | Encode the supplied value. Validate it first if required. |
| A model for another tool | `shape.json_schema<User>()?` | Render the rules supported by JSON Schema. |

## Contents

- [First example](#first-example)
- [Read and write JSON](#read-and-write-json)
- [Narrow derives](#narrow-derives)
- [Fields, enums, and JSON names](#fields-enums-and-json-names)
- [Built-in rules](#built-in-rules)
- [Built-in format types](#built-in-format-types)
- [Normalize and transform](#normalize-and-transform)
- [Your own checks and third-party annotations](#your-own-checks-and-third-party-annotations)
- [Descriptions, examples, and JSON Schema](#descriptions-examples-and-json-schema)
- [Runtime models and historical defaults](#runtime-models-and-historical-defaults)
- [Limits and errors](#limits-and-errors)
- [Coming from Pydantic](#coming-from-pydantic)

## First example

[Set up the example workspace](../README.md#run-the-guides-from-a-checkout). Replace `main.blood` with this program and run `blood run`.

```blood
namespace example

@derive(shape.Schema)
pub struct User {
    @shape.str(min_len: 2)
    pub name: str
    @shape.num(min: 18)
    pub age: u8
}

pub fn main() {
    provide { std.sys.Host } {
        let user = User { name: "A", age: 16 }

        match (try user.validate()) {
            .Ok(_) => std.sys.Stdio.eprintln("Looks good"),
            .Err(error) => {
                for issue in error.issues {
                    std.sys.Stdio.eprintln("${issue.path}: ${issue.message}")
                }
            }
        }
    }
}
```

It prints every problem at once:

```text
/name: Must contain at least 2 characters
/age: Must be greater than or equal to 18
```

Change the values to `"Ada"` and `36`, and it prints `Looks good`.

Creating a struct does not check it. If you only need yes or no, use `shape.is_valid(user)`.

**Run the remaining examples** by appending the Blood blocks to `main.blood` in order. Keep the `User` type above and run `blood test -k "guide:"` after each test. The tests use `?` to propagate unexpected failures and `try` to inspect expected ones.

## Read and write JSON

`shape.parse` reads JSON, runs normalizers and transforms, and checks rules in one step:

```blood
test "guide: parse a user" {
    let user = shape.parse<User>(r#"{"name":"Ada","age":36}"#)?
    assert user.name == "Ada"
}
```

A decoding failure stops at the malformed value or missing field. If decoding succeeds, validation collects rule violations up to the configured limits. Both paths return `shape.Error`. A string such as `"36"` cannot fill a numeric field.

To write JSON, use Blood's own function:

```blood
test "guide: write JSON" {
    let user = User { name: "Ada", age: 36 }
    assert std.json.encode(user) == r#"{"name":"Ada","age":36}"#
}
```

## Narrow derives

`@derive(shape.Schema)` implements `std.Json`, `shape.Validate` and `shape.Describe`. Use a narrower derive when you already have a serializer or need only one operation.

- `@derive(shape.Validator)` implements `shape.Validate` plus all rule annotations (`@shape.field`, `@shape.variant`, `@shape.str`, `@shape.num`, `@shape.dec`, `@shape.list`) without generating `std.Json` or `shape.Describe`.
- `@derive(shape.Descriptor)` implements `shape.Describe` plus rule annotations without generating `std.Json` or `shape.Validate`.

You can combine them (`@derive(shape.Validator, shape.Descriptor)`) or pair either with `@derive(shape.Codec)` (see [Binary Wire Codec](wire-codec.md)).

## Fields, enums, and JSON names

### Optional fields and defaults

```blood
@derive(shape.Schema)
pub struct Profile {
    pub name: str               // required
    pub bio: Option<str>        // may be missing
    pub language: str = "en"    // "en" if missing
}
```

```blood
test "guide: read missing fields" {
    let profile = shape.parse<Profile>(r#"{"name":"Ada"}"#)?
    assert profile.bio == .None
    assert profile.language == "en"
}
```

### Lists and nested structs

```blood
@derive(shape.Schema)
pub struct Team {
    @shape.list(min_items: 1, max_items: 10)
    pub members: Vec<User>
    @shape.list(unique_items)
    @shape.str(min_len: 2)      // for each tag
    pub tags: Vec<str> = []
}
```

The path shows where the problem is. Counting starts at 0:

```blood
test "guide: locate a nested issue" {
    let raw = r#"{"members":[{"name":"Ada","age":36},{"name":"Bo","age":3}]}"#
    let .Err(error) = try shape.parse<Team>(raw) else { assert false; return }
    assert error.issues[0].path == "/members/1/age"
}
```

You can also read a list directly:

```blood
test "guide: read a list" {
    let users = shape.parse<Vec<User>>(r#"[{"name":"Ada","age":36}]"#)?
    assert users.len() == 1
}
```

### Enums and `@shape.variant`

Use `@shape.Schema(tag: ..., case: ...)` on enums and `@shape.variant(...)` on individual variants (`name`, `title`, `description`, `deprecated`, `read_only`, `write_only`, `examples`):

```blood
@derive(shape.Schema)
@shape.Schema(tag: "kind", case: .SnakeCase)
pub enum Contact {
    Anonymous,
    @shape.variant(description: "Verified email contact")
    Email { pub address: shape.Email },
}
```

```blood
test "guide: decode a tagged enum" {
    let contact = shape.parse<Contact>(r#"{"kind":"email","address":"ada@example.com"}"#)?
    assert contact is .Email { .. }
}
```

### Reusable transparent types

Write a rule once and use it in many structs. With `transparent`, the JSON representation is still plain text:

```blood
@derive(shape.Schema)
@shape.Schema(transparent)
pub struct Handle {
    @shape.str(min_len: 3, starts_with: "@")
    pub value: str
}

@derive(shape.Schema)
pub struct Post {
    pub author: Handle
    pub mentions: Vec<Handle> = []
}
```

```blood
test "guide: read a transparent type" {
    let post = shape.parse<Post>(r#"{"author":"@ada"}"#)?
    assert post.author.value == "@ada"
}
```

### Field casing, aliases, and `@shape.field`

Use `field_case` (`shape.FieldCase`: `.Keep`, `.CamelCase`, `.SnakeCase`, `.KebabCase`, `.PascalCase`, `.ScreamingSnakeCase`) on `@shape.Schema`, and `@shape.field(...)` on individual fields (`name`, `alias`, `id`, `since`, `version`, `omit_empty`, `default`, `historical_empty`, `title`, `description`, `deprecated`, `read_only`, `write_only`, `examples`, `check`, `transform`, `message`):

```blood
@derive(shape.Schema)
@shape.Schema(field_case: .CamelCase, deny_unknown_fields)
pub struct Address {
    pub postal_code: str        // "postalCode" in JSON
    @shape.field(name: "town", alias: "city")
    pub city_name: str          // writes "town", also reads "city"
}
```

```blood
test "guide: accept an alias and write the canonical name" {
    let address = shape.parse<Address>(r#"{"postalCode":"1000","city":"Ljubljana"}"#)?
    assert std.json.encode(address) == r#"{"postalCode":"1000","town":"Ljubljana"}"#
}
```

`deny_unknown_fields` refuses keys that are not in the struct. Without it, they are ignored. An alias accepts an old input key. Output always uses the canonical key. Sending both names for the same field is a duplicate.

Use `@shape.Schema(name: "app.Address", version: 1)` to give a schema a stable identity. Within one generated description, each name must refer to one definition. Reusing the same type is fine. Combining different definitions with the same name fails with `UnsupportedProfile`. Give them distinct names or describe each version separately.

### Partial updates (`std.FieldPatch`)

Use `std.FieldPatch` to distinguish "not sent" from "set to null":

```blood
@derive(shape.Schema)
pub struct EditProfile {
    pub bio: std.FieldPatch<str>
}
```

```blood
test "guide: distinguish omission from null" {
    assert shape.parse<EditProfile>("{}")?.bio is .Unchanged
    assert shape.parse<EditProfile>(r#"{"bio":null}"#)?.bio is .Clear
    assert shape.parse<EditProfile>(r#"{"bio":"Hi"}"#)?.bio is .Set { .. }
}
```

## Built-in rules

| You want | Write this above the field |
|---|---|
| Text that is not empty | `@shape.str(min_len: 1)` |
| Text of 2 to 50 characters | `@shape.str(min_len: 2, max_len: 50)` |
| Text that is not just whitespace | `@shape.str(not_blank)` |
| Text with a prefix, suffix or substring | `@shape.str(starts_with: "v", ends_with: ".txt", contains: "-")` |
| Only ASCII characters | `@shape.str(ascii)` |
| Only ASCII letters and digits | `@shape.str(alphanumeric)` |
| Reject uppercase or lowercase ASCII letters | `@shape.str(lowercase)` or `@shape.str(uppercase)` |
| Trim or change ASCII case before checks | `@shape.str(trim, to_lower)` or `to_upper` |
| Normalize Unicode text to NFC before checks | `@shape.str(nfc)` |
| A number from 1 to 10 | `@shape.num(min: 1, max: 10)` |
| A number above 0 (strict bound) | `@shape.num(gt: 0)` (also `lt`, `multiple_of`) |
| A price of at least 0.01 | `@shape.dec(min: "0.01")` (also `max`, `gt`, `lt`, `multiple_of`) |
| A list of 1 to 5 items | `@shape.list(min_items: 1, max_items: 5)` |
| A list without duplicates | `@shape.list(unique_items)` |

> **Migrating from `v0.4.0`:** rename `@shape.number(...)` to `@shape.num(...)` and `@shape.decimal(...)` to `@shape.dec(...)`. The shorter `dec` name also avoids colliding with Blood's external `decimal` package (used by `otel`).

## Built-in format types

Use a `shape.*` type directly as a field or command-line argument. Each type also has a `shape.is_valid_*` helper (for example, `shape.is_valid_email` or `shape.is_valid_hex_color`) and matching `shape.Field.*` / `shape.TypeRef.*` builders for dynamic models.

| Type | JSON Schema `format` | Checks |
|---|---|---|
| `shape.Email` | `email` | Email address |
| `shape.Uuid` | `uuid` | UUID |
| `shape.Ulid` | `ulid` | 26-character Crockford Base32 ULID |
| `shape.Uri` | `uri` | URI |
| `shape.Url` | `url` | HTTP or HTTPS URL |
| `shape.Slug` | `slug` | Lowercase ASCII alphanumeric URL slug separated by hyphens |
| `shape.Date` | `date` | Date (`YYYY-MM-DD`) |
| `shape.Time` | `time` | RFC 3339 time with time zone |
| `shape.DateTime` | `date-time` | RFC 3339 date and time with time zone |
| `shape.Duration` | `duration` | ISO 8601 / RFC 3339 duration (e.g. `P1D`, `PT30S`) |
| `shape.Ipv4` | `ipv4` | IPv4 address |
| `shape.Ipv6` | `ipv6` | IPv6 address |
| `shape.Ip` | `ip` | IPv4 or IPv6 address |
| `shape.Cidr` | `cidr` | IPv4 or IPv6 CIDR network range |
| `shape.Hostname` | `hostname` | Hostname |
| `shape.Phone` | `e164` | E.164 international phone number (e.g. `+14155552671`) |
| `shape.Semver` | `semver` | Semantic Version 2.0.0 |
| `shape.Hex` | `hex` | Hexadecimal digits |
| `shape.Base64` | `base64` | RFC 4648 standard Base64 |
| `shape.HexColor` | `hex-color` | CSS hex color (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`) |

## Normalize and transform

Use `@shape.str(trim)` to remove surrounding ASCII whitespace, `nfc` to normalize Unicode text to Canonical Composition (NFC), and optionally one ASCII case conversion (`to_lower` or `to_upper`). Already clean strings (and pure ASCII for `nfc`) need no allocation. These options work on strings and built-in format types, including `Option<T>`, `std.FieldPatch<T>`, `Vec<T>`, and `Map<str, T>`.

For custom changes, put `@shape.field(transform: my_fn)` on a struct field or `@shape.Schema(transform: my_fn)` on a whole struct or enum. The function takes the value by `mut`. On an enum, put field normalizers inside a nested struct or transform the whole enum.

```blood
@derive(shape.Schema)
pub struct SignUp {
    @shape.str(trim, to_lower)
    @shape.field(transform: strip_trailing_dot, check: is_allowed_domain, message: "Domain not allowed")
    pub email: shape.Email
    @shape.str(trim, min_len: 2)
    pub name: str
}

pub fn strip_trailing_dot(mut email: shape.Email) {
    if (try email.value.strip_suffix(".")) is .Ok(shorter) { email.value = shorter }
}

pub fn is_allowed_domain(email: shape.Email) -> bool {
    !email.value.ends_with("@blocked.test")
}
```

```blood
test "guide: normalize values before checking" {
    let from_json = shape.parse<SignUp>(r#"{"email":"  Ada@Example.COM. ","name":" Ada "}"#)?
    assert from_json.email.value == "ada@example.com"
    assert from_json.name == "Ada"

    // In memory, validate() and shape.is_valid() stay read-only.
    // Use shape.clean(move value) to normalize and validate, or shape.normalize(mut value) in place.
    let raw = SignUp { email: shape.Email { value: "  Ada@Example.COM. " }, name: " Ada " }
    let clean = shape.clean(move raw)?
    assert clean.email.value == "ada@example.com"
}
```

### Normalization and hook execution order

`shape.parse`, `shape.config.load` / `decode`, `shape.grpc.clean` / `handle_unary` / `dispatch_unary`, and the generated HTTP, MCP, CLI, and JSON-RPC handlers normalize before validation in this exact order:

1. For each field in declaration order:
   1. Normalize nested child models.
   2. Trim ASCII whitespace (`trim`).
   3. Apply ASCII case conversion (`to_lower` or `to_upper`).
   4. Normalize Unicode to NFC (`nfc`).
   5. Run the field transform (`@shape.field(transform: ...)`).
2. Run the whole-model transform (`@shape.Schema(transform: ...)`).
3. Validate all field rules, field checks, and model checks on the normalized result.

Use `shape.cli.Args` for CLI records that need normalization; a standalone `cli.Value.read` checks a format immediately.

`Description.validate_json` checks the supplied JSON without running transforms. JSON Schema omits transforms, custom checks, and text predicates such as `contains` and `not_blank`.

## Your own checks and third-party annotations

### Field and model validators

Write a function that returns `true` if the value is fine. Use it on a single field (`@shape.field(check: ...)`) or on the whole struct (`@shape.Schema(check: ...)`):

```blood
@derive(shape.Schema)
@shape.Schema(check: ends_after_start, message: "End must be after start")
pub struct Booking {
    @shape.field(check: is_open, message: "The studio is closed")
    pub room: str
    pub start: u8
    pub end: u8
}

pub fn is_open(room: str) -> bool { room != "studio" }
pub fn ends_after_start(booking: Booking) -> bool { booking.start < booking.end }
```

```blood
test "guide: check a booking" {
    assert shape.is_valid(Booking { room: "kitchen", start: 9, end: 10 })
    assert !shape.is_valid(Booking { room: "studio", start: 9, end: 10 })
    assert !shape.is_valid(Booking { room: "kitchen", start: 10, end: 9 })
}
```

### Writing your own rule annotation

You can publish your own rules as a package. This example adds `@custom.Password`:

```blood
namespace custom

/// Options of `@custom.Password(..)`. A field without a default is a required option.
@derive(Copy)
pub struct PasswordOptions {
    pub min_len: u64 = 8
    pub require_number: bool = false
}

/// The annotation. `uses:` lists the options, then every type it checks.
@deriver(shape.derive_options, attrs: PasswordOptions, uses: [PasswordOptions, PasswordStr])
pub trait Password {
    fn options(slot: u64) -> PasswordOptions
}

/// The field type. `value` is a `str` or a number.
@derive(shape.CustomValue, Eq)
pub struct PasswordStr {
    pub value: str
    pub link: shape.Link<PasswordRules<PasswordOptions>> = shape.Link {}
}

/// Connects the type to its rules. `M` is the model, which Shape puts in place of `PasswordOptions`.
@derive(Copy)
pub struct PasswordRules<M> {}

impl<M: Password> shape.FieldRules<str> for PasswordRules<M> {
    fn check(slot: u64, value: str, mut ctx: shape.Context) {
        check_password(value, Password.options<M>(slot), mut ctx)
    }
    fn constraints(slot: u64) -> shape.Constraints {
        shape.Constraints { min_len: .Some(Password.options<M>(slot).min_len) }
    }
}

pub fn check_password(text: str, rules: PasswordOptions, mut ctx: shape.Context) {
    let length: u64 = 0
    let has_number = false
    for c in text.chars() {
        length += 1
        if c >= '0' && c <= '9' { has_number = true }
    }
    if length < rules.min_len {
        ctx.record(.MinLen, "Use at least ${rules.min_len} characters")
    }
    if rules.require_number && !has_number {
        ctx.record(.Custom, "Add a number")
    }
}
```

Return to the app namespace and use the new annotation on a field.

```blood
namespace example

@derive(shape.Schema, custom.Password)
pub struct Credentials {
    @custom.Password(min_len: 12, require_number: true)
    pub password: custom.PasswordStr
}

test "guide: apply a custom rule" {
    assert (try shape.parse<Credentials>(r#"{"password":"short"}"#)).is_err()
    assert (try shape.parse<Credentials>(r#"{"password":"sample-value-7"}"#)).is_ok()
}
```

Always use the package's type for the field. On a plain `str`, a forgotten `custom.Password` in the derive means the rule is silently ignored.

## Descriptions, examples, and JSON Schema

Render Draft 2020-12 JSON Schema for any `@derive(shape.Schema)` or `@derive(shape.Descriptor)` type:

```blood
test "guide: render the user schema" {
    let schema = shape.json_schema<User>()?
    let text = std.json.encode(schema)
    assert text.contains("minLength")
}
```

### Doc comments, `description`, `examples`, and `deprecated`

A `///` doc comment becomes the description of a type, field, or variant. Pass `description: "..."` explicitly on `@shape.Schema`, `@shape.field`, or `@shape.variant` when the schema text should differ from the code doc comment:

```blood
/// A person who can sign in.
@derive(shape.Schema)
@shape.Schema(title: "Account")
pub struct Account {
    /// The name on the profile page.
    @shape.field(examples: r#"["Ada", "Grace"]"#)
    pub name: str

    /// Use `name` instead.
    @shape.field(deprecated)
    pub nickname: Option<str>
}
```

The schema of `name` is now:

```json
{"type": "string", "description": "The name on the profile page.", "examples": ["Ada", "Grace"]}
```

Write `examples` as a JSON list. Shape does not check them against your rules. Your [OpenAPI document](adapters.md#openapi-and-checked-responses) includes descriptions, deprecation markers, and examples automatically.

### Schemas for AI models (`LlmStrict`)

Use `.LlmStrict` for structured-output schemas. It keeps descriptions and enforces strict object shapes, while leaving out `examples`:

```blood
test "guide: render a strict schema" {
    let schema = shape.json_schema_with<User>(.LlmStrict)?
    assert std.json.encode(schema).contains("additionalProperties")
}
```

Always read the model's answer back through `shape.parse`: a JSON Schema cannot express custom checks or transforms.

## Runtime models and historical defaults

### Dynamic models without a struct

For fields you only know when the program runs, such as a user-defined form, build a `shape.Model` with `shape.Field`:

```blood
test "guide: check a dynamic form" {
    let form = shape.Model.record("app.Newsletter")
        .field(shape.Field.email("email"))
        .field(shape.Field.list("topics", .Str).max_items(3).optional())
        .build()?

    assert form.is_valid_json(r#"{"email":"ada@example.com"}"#)
    assert !form.is_valid_json(r#"{"email":"oops"}"#)
}
```

Or load an existing JSON Schema into a `shape.Description`:

```blood
test "guide: import a minimum" {
    let positive = shape.Description.from_json_schema(r#"{"type":"integer","minimum":1}"#)?
    assert positive.is_valid_json("5")
    assert !positive.is_valid_json("0")
}
```

### Historical defaults (`HistoricalDefault`)

An older record with no `roles` should keep an empty list even after new users start with `["guest"]`. Pin that fact in the description. Your [migration callback](migrations.md#unified-conversion-order) applies the historical default. Ordinary JSON parsing still uses the initializer.

```blood
@derive(shape.Schema)
@shape.Schema(name: "app.User", version: 3)
pub struct UserV3 {
    pub name: str
    @shape.field(since: 2, historical_empty)
    pub roles: Vec<str> = ["guest"]
}

test "guide: read a historical default" {
    let desc = shape.describe<UserV3>()?
    assert desc.require_historical_default("app.User", "roles")? == shape.HistoricalDefault.EmptyList
}
```

For dynamic models, use `shape.Field.default_empty()` (accepts absent or `[]`/`{}`/`""`, rejects explicit `null`) or `.historical_default(shape.HistoricalDefault.EmptyList)`. Computed initializers without a pinned historical default resolve to `shape.HistoricalDefault.Unknown` and fail `require_historical_default`.

## Limits and errors

### Resource limits (`shape.Limits`)

`parse` checks the raw JSON size before decoding. `clean` and `validate_with` work on values already in memory, so they cannot limit the original input size. Each function accepts `shape.Limits` (optional on `parse` and `clean`, defaulting to `shape.Limits {}`).

```blood
test "guide: enforce an input budget" {
    let limits = shape.Limits { max_input_bytes: 4096 }
    let user = shape.parse<User>(r#"{"name":"Ada","age":36}"#, limits)?
    assert user.age == 36
    let too_small = shape.Limits { max_input_bytes: 1 }
    let .Err(err) = try shape.parse<User>("{}", too_small) else { assert false; return }
    assert err.issues[0].code == .LimitExceeded
}
```

Default limits (`shape.Limits {}`):

| Field | Default | Meaning |
|---|---|---|
| `max_input_bytes` | `8_388_608` (8 MiB) | Maximum raw JSON input size |
| `max_depth` | `128` | Maximum nested container depth |
| `max_issues` | `64` | Maximum issues collected before setting `truncated: true` |
| `max_path_bytes` | `4096` | Maximum RFC 6901 JSON Pointer path length per issue |
| `max_unique_comparisons` | `1_000_000` | Maximum pairwise checks for `@shape.list(unique_items)` |

### Structured errors and JSON Pointer paths

```blood
test "guide: inspect the first issue" {
    let .Err(error) = try shape.parse<User>(r#"{"name":"A","age":36}"#) else { assert false; return }
    let issue = error.issues[0]
    assert issue.path == "/name"
    assert issue.code == .MinLen
    assert issue.message == "Must contain at least 2 characters"
}
```

Show `message` to people and match on `code` in your program, because human messages can evolve. `shape.Error` encodes directly with `std.json.encode(error)`:

```json
{"issues":[{"path":"/name","code":"min_len","message":"Must contain at least 2 characters"}],"truncated":false}
```

Read `path` as a JSON Pointer. The empty string points at the root and `/members/1/age` points at the second member’s age. In a field name, `~1` means `/` and `~0` means `~`. For a decode error also check `at` (byte offset) and `field` when present. If `truncated` is true there may be more issues.

**`shape.IssueCode` variants:**

- **Decode & presence:** `Decode`, `Missing`
- **Numbers & decimals:** `Min`, `Gt`, `Max`, `Lt`, `MultipleOf`, `Finite`
- **Strings:** `MinLen`, `MaxLen`, `StartsWith`, `EndsWith`, `Contains`, `NotBlank`, `Ascii`, `Alphanumeric`, `Lowercase`, `Uppercase`
- **Lists:** `MinItems`, `MaxItems`, `UniqueItems`
- **Formats & custom rules:** `Format`, `Custom`
- **Budgets & profiles:** `InvalidLimits`, `LimitExceeded`, `UnsupportedProfile`

## Coming from Pydantic

| Pydantic | Shape |
|---|---|
| `class User(BaseModel)` | `@derive(shape.Schema)` on a struct |
| `Field(min_length=2)`, `Field(ge=18)` | `@shape.str(min_len: 2)`, `@shape.num(min: 18)` |
| `User.model_validate_json(raw)` | `shape.parse<User>(raw)?` |
| `user.model_dump_json()` | `std.json.encode(user)` |
| `@field_validator`, `@model_validator` | `@shape.field(check: ...)`, `@shape.Schema(check: ...)` |
| `Field(description="..")` | a `///` comment above the field |
| `Field(examples=["Ada"])` | `@shape.field(examples: r#"["Ada"]"#)` |
| `User.model_json_schema()` | `shape.json_schema<User>()?` |

- Creating a struct does not check it. Call `validate()`, `shape.is_valid(value)`, or `shape.clean(move value)`.
- Types are not coerced: `"18"` is not a number.

---

[← Back to README](../README.md) · Next: [Binary Wire Codec & Record Evolution →](wire-codec.md)
