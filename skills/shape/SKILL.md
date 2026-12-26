---
name: shape
description: Check data in Blood with the shape package. Use when code imports shape, reads JSON from outside, or needs validated HTTP requests, MCP tools or a JSON Schema.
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

- **How to do something:** the README for the version in `package.blood`. With tag `v0.1.0`, read `https://raw.githubusercontent.com/bitblood/shape/v0.1.0/README.md`. It has a working example for every task.
- **Exact names:** `blood map --sig 'shape.*'` and `blood show --docs shape.parse`.
- **Permissions:** `shape` needs none. `shape.http` and `shape.mcp` are separate packages that do. Copy their `package.blood` blocks from "Install for HTTP" and "Install for MCP" in the README.

## String rules and built-in format types

- **`@shape.Str` validation rules (10):** `min_len` (`.MinLen`), `max_len` (`.MaxLen`), `starts_with` (`.StartsWith`), `ends_with` (`.EndsWith`), `contains` (`.Contains`), `not_blank: true` (`.NotBlank`), `ascii: true` (`.Ascii`), `alphanumeric: true` (`.Alphanumeric`), `lowercase: true` (`.Lowercase`), `uppercase: true` (`.Uppercase`).
- **Built-in format types in `shape.*` (20):** `Email` (`email`), `Uuid` (`uuid`), `Ulid` (`ulid`), `Uri` (`uri`), `Url` (`url`), `Slug` (`slug`), `Date` (`date`), `Time` (`time`), `DateTime` (`date-time`), `Duration` (`duration`), `Ipv4` (`ipv4`), `Ipv6` (`ipv6`), `Ip` (`ip`), `Cidr` (`cidr`), `Hostname` (`hostname`), `Phone` (`e164`), `Semver` (`semver`), `Hex` (`hex`), `Base64` (`base64`), `HexColor` (`hex-color`). Each has a `shape.is_valid_*` function and `shape.TypeRef.*` / `shape.Field.*` builders.

## Mistakes the compiler does not report

- **Reading with `std.json.decode`** skips every rule. Use `shape.parse`. For writing, `std.json.encode` is right.
- **Creating a struct** checks nothing. Call `validate()`, or `shape.is_valid(value)` for yes or no.

So test one good and one bad value for every rule you add. Run `blood check` too: `blood test` alone can pass while a wrong rule, such as `@shape.Number` on a `str`, is left out.

## Also easy to get wrong

- Limits of `@shape.Decimal` are text: `min: "0.01"`. A bare `0.01` ends in "construct: malformed".
- `"36"` is not a number, and unknown JSON keys are ignored. Refuse them with `@shape.Schema(deny_unknown_fields)`.
- Decide on `issue.code`, show `issue.message`. Messages can change.
- A JSON Schema does not include your own `check:` functions. Read what an AI model returns with `shape.parse`.
- An MCP server talks over standard output. Print your own messages with `eprintln`, never `println`.
