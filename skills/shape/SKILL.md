---
name: shape
description: Check data in Blood with the shape package. Use when code imports shape, reads JSON from outside, or needs validated HTTP requests, MCP tools, command-line arguments or a JSON Schema.
---

# Use shape

Rules go on a struct. `shape.parse` reads JSON and checks it in one step:

```blood
@derive(shape.Schema)
pub struct User {
    @shape.Str(min_len: 2)
    pub name: str
    @shape.Number(min: 18)
    pub age: u8
}

test "read a user" {
    assert shape.parse<User>(r#"{"name":"Ada","age":36}"#)?.age == 36
    assert (try shape.parse<User>(r#"{"name":"A","age":36}"#)) is .Err(_)
}
```

## Look it up, do not guess

- **How to do something:** the README for the version in `package.blood`. With tag `v0.2.0`, read `https://raw.githubusercontent.com/bitblood/shape/v0.2.0/README.md`. It has a working example for every task.
- **Exact names:** `blood map --sig 'shape.*'` and `blood show --docs shape.parse`.
- **Permissions.** `shape` needs none. Install `shape.cli` separately from `pkg/shape/cli` with `--name shape.cli --caps Env,Stdio`. For `shape.http` and `shape.mcp`, copy the `package.blood` blocks from "Install for HTTP" and "Install for MCP" in the README.

## String rules and built-in format types

- **`@shape.Str` validation rules (10):** `min_len` (`.MinLen`), `max_len` (`.MaxLen`), `starts_with` (`.StartsWith`), `ends_with` (`.EndsWith`), `contains` (`.Contains`), `not_blank: true` (`.NotBlank`), `ascii: true` (`.Ascii`), `alphanumeric: true` (`.Alphanumeric`), `lowercase: true` (`.Lowercase`), `uppercase: true` (`.Uppercase`).
- **`@shape.Str` normalizers (3):** `trim: true`, `to_lower: true`, `to_upper: true`. Trimming and case changes use ASCII. Already clean text needs no allocation. Pick one case conversion. These work on `str`, built-in format types, `Option<T>`, `std.FieldPatch<T>`, `Vec<T>`, and `Map<str, T>`.
- **Built-in format types in `shape.*` (20):** `Email` (`email`), `Uuid` (`uuid`), `Ulid` (`ulid`), `Uri` (`uri`), `Url` (`url`), `Slug` (`slug`), `Date` (`date`), `Time` (`time`), `DateTime` (`date-time`), `Duration` (`duration`), `Ipv4` (`ipv4`), `Ipv6` (`ipv6`), `Ip` (`ip`), `Cidr` (`cidr`), `Hostname` (`hostname`), `Phone` (`e164`), `Semver` (`semver`), `Hex` (`hex`), `Base64` (`base64`), `HexColor` (`hex-color`). Each has a `shape.is_valid_*` function, `shape.TypeRef.*` / `shape.Field.*` builders, and `cli.Value` support.

## Normalize and transform

On a struct field, use `@shape.Schema(transform: my_fn)` with a function that takes the field by `mut`. A transform on a struct or enum takes the whole model. To normalize a field inside an enum variant, wrap it in a struct.

```blood
@derive(shape.Schema)
pub struct SignUp {
    @shape.Str(trim: true, to_lower: true)
    @shape.Schema(transform: strip_trailing_dot, check: is_allowed_domain, message: "Domain not allowed")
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

- For each field, Shape normalizes children, trims text, changes ASCII case and runs the field transform. The model transform runs after the fields and before validation.
- `shape.parse`, `shape.parse_with` and generated HTTP, MCP and Shape CLI handlers normalize automatically. In memory, `value.validate()` and `shape.is_valid(value)` only check. Use `shape.normalize(mut value)` to mutate in place.
- `Description.validate_json` checks the supplied JSON without transforms. JSON Schema omits transforms, custom checks and text predicates such as `contains`.
- `alphanumeric` accepts ASCII letters and digits. Case rules reject the opposite ASCII case. Use `not_blank` to reject empty or whitespace-only text.

## Command line

Check that `blood show --sig shape.cli.Args` finds the derive in your installed version. For a struct, use `@derive(shape.cli.Args, shape.Schema)` with Blood's `@cli.Command` annotations. For a service, use `@derive(shape.cli.App)`, provide `Users.Cli.App` alongside your `Users` layer and call `shape.cli.run("users", "1.0.0")`.

Nested structs contribute their fields to the same command. Give each field a unique Blood name and each option a unique spelling. To read a custom `cli.Value` struct as one value, annotate that field with `@cli.Command(long: "id")`. Put repeated positional arguments last.

## Mistakes the compiler does not report

- **Reading with `std.json.decode`** skips every rule. Use `shape.parse`. For writing, `std.json.encode` is right.
- **Creating a struct** checks nothing. Call `validate()` (or `shape.is_valid(value)` for yes or no), or `shape.clean(move value)` when you also want normalizers and `transform:` to run.

So test one good and one bad value for every rule you add. Run `blood check` too: `blood test` alone can pass while a wrong rule, such as `@shape.Number` on a `str`, is left out.

## Also easy to get wrong

- Limits of `@shape.Decimal` are text: `min: "0.01"`. A bare `0.01` ends in "construct: malformed".
- `"36"` is not a number, and unknown JSON keys are ignored. Refuse them with `@shape.Schema(deny_unknown_fields)`.
- Decide on `issue.code`, show `issue.message`. Messages can change.
- A JSON Schema does not include your own `check:` functions. Read what an AI model returns with `shape.parse`.
- An MCP server talks over standard output. Print your own messages with `eprintln`, never `println`.
