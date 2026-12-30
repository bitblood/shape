![Shape — Schemas & validation for Blood](assets/banner.jpg)

# Shape

Check your data in Blood. Write your rules on a struct, and Shape tells you what is wrong with a value. If you know Pydantic, you know the idea.

> Shape and Blood are at an early stage. Things can still change between versions.

## Contents

- [Common rules](#common-rules)
- [Read and write JSON](#read-and-write-json)
- [HTTP](#http)
- [MCP](#mcp)
- [Command line](#command-line)
- [Config](#config)
- [JSON-RPC](#json-rpc)
- [gRPC](#grpc)
- [Fields and types](#fields-and-types)
- [Your own checks](#your-own-checks)
- [Normalize and transform](#normalize-and-transform)
- [Errors](#errors)
- [JSON Schema](#json-schema)
- [Advanced](#advanced)
- [Coming from Pydantic](#coming-from-pydantic)

## Install

Run this in your app's folder to install Shape. The core library needs no permissions. The [command line](#command-line), [HTTP](#install-for-http), [MCP](#install-for-mcp), [config](#config), [JSON-RPC](#json-rpc) and [gRPC](#grpc) adapters are separate packages.

```sh
blood pkg add github:bitblood/shape@v0.3.1 --path pkg/shape
```

### Use it with a coding agent

Claude Code, Codex, Cursor and others can learn Shape from [our skill](skills/shape/SKILL.md). Run this in your project:

```sh
npx skills add bitblood/shape --skill shape
```

Then ask, for example: "Check the sign-up form with shape."

## First example

Create an app with `blood new example`, install `shape` inside `example`, replace `main.blood` with this program, and run `blood run`:

```blood
namespace example

@derive(shape.Schema)
pub struct User {
    @shape.Str(min_len: 2)
    pub name: str
    @shape.Number(min: 18)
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

**Remember to call `validate()`.** Creating a struct does not check it. If you only need yes or no, use `shape.is_valid(user)`.

## Common rules

| You want | Write this above the field |
|---|---|
| Text that is not empty | `@shape.Str(min_len: 1)` |
| Text of 2 to 50 characters | `@shape.Str(min_len: 2, max_len: 50)` |
| Text that is not just whitespace | `@shape.Str(not_blank: true)` |
| Text with a prefix, suffix or substring | `@shape.Str(starts_with: "v", ends_with: ".txt", contains: "-")` |
| Only ASCII characters | `@shape.Str(ascii: true)` |
| Only ASCII letters and digits | `@shape.Str(alphanumeric: true)` |
| Reject uppercase or lowercase ASCII letters | `@shape.Str(lowercase: true)` or `@shape.Str(uppercase: true)` |
| Trim or change ASCII case before checks | `@shape.Str(trim: true, to_lower: true)` or `to_upper: true` |
| Normalize Unicode text to NFC before checks | `@shape.Str(nfc: true)` |
| A number from 1 to 10 | `@shape.Number(min: 1, max: 10)` |
| A number above 0 | `@shape.Number(gt: 0)` |
| A price of at least 0.01 | `@shape.Decimal(min: "0.01")` |
| A list of 1 to 5 items | `@shape.List(min_items: 1, max_items: 5)` |
| A list without duplicates | `@shape.List(unique_items: true)` |

### Built-in format types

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

## Read and write JSON

`shape.parse` reads JSON and checks it in one step:

```blood
let user = shape.parse<User>(r#"{"name":"Ada","age":36}"#)?
assert user.name == "Ada"
```

It fails if the JSON is broken or a rule is not met. The error has the same `issues` as above.

To write JSON, use Blood's own function:

```blood
let user = User { name: "Ada", age: 36 }
assert std.json.encode(user) == r#"{"name":"Ada","age":36}"#
```

## HTTP

`shape.http` checks requests before they reach your code. Bad requests get a `422` with the same issues as above.

It works with Blood's own `http` package. Keep your `@http.get`, `@http.post` and other annotations, and replace `@derive(http.Api)` with `@derive(shape.http.Api)`.

```blood
@derive(shape.http.Api)
pub service Users {
    @http.post(path: "/users", status: 201)
    fn create(body: User) -> str
}

pub layer Live: Users {
    fn create(body: User) -> str { "Welcome, ${body.name}" }
}
```

Try it without starting a server:

```blood
provide { Live, Users.Http.App } {
    let good = http.call_req(http.TestReq.post("/users").body_json(r#"{"name":"Ada","age":36}"#))
    assert good.status == 201
    assert good.body_text()? == "Welcome, Ada"

    let bad = http.call_req(http.TestReq.post("/users").body_json(r#"{"name":"A","age":36}"#))
    assert bad.status == 422
}
```

### Install for HTTP

HTTP needs more permissions. Put this in `package.blood` and run `blood pkg lock`:

```blood
Package {
    name: "example"
    deps: [
        Dep { name: "shape", source: .Git { url: "https://github.com/bitblood/shape.git", tag: "v0.3.1", path: "pkg/shape" } }
        Dep {
            name: "shape.http"
            source: .Git { url: "https://github.com/bitblood/shape.git", tag: "v0.3.1", path: "pkg/shape/http" }
            caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler]
        }
        Dep { name: "http", source: .Blood, caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler] }
    ]
    grants: [
        Grant { via: ["http", "schedule"], source: .Blood, caps: [.Clock] }
        Grant { via: ["http", "tls"], source: .Blood, caps: [.Fs] }
        Grant { via: ["http", "tls.io"], source: .Blood, caps: [.Fs, .Net] }
    ]
}
```

In a workspace, move `grants` to `workspace.blood`.

### Paths, queries, forms and headers

```blood
@derive(http.ParamValue, shape.Schema)
@shape.Schema(transparent)
pub struct Username {
    @shape.Str(min_len: 3)
    pub value: str
}

@derive(http.Query, shape.Schema)
pub struct Page {
    @shape.Number(min: 1, max: 100)
    pub limit: u64 = 20
}

@derive(http.Query, shape.Schema)
pub struct Login {
    pub user: Username
    @shape.Str(min_len: 8)
    pub password: str
}

@derive(shape.http.Api)
@http.Api(prefix: "/v1")
pub service Shop {
    @http.get(path: "/users/{name}/orders")     // /v1/users/ada/orders?limit=5
    @http.query_struct(page)
    fn orders(name: Username, page: Page) -> str

    @http.get(path: "/me")
    @http.headers(tenant: "X-Tenant")
    fn me(tenant: Username) -> str

    @http.post(path: "/login")
    @http.form(login)
    fn login(login: Login) -> str
}
```

To rename a field of a query or form, write both `@http.Query(name: "q")` and `@shape.Schema(rename: "q")`.

### OpenAPI

```blood
let document = std.json.encode(Users.Http.openapi()?)
```

Tools such as Swagger UI can read this document. It includes your rules, [descriptions and examples](#descriptions-and-examples).

### Skip the checks for one input

```blood
@derive(std.Json)
pub struct Draft { pub text: str }

@derive(shape.http.Api)
pub service Drafts {
    @http.post(path: "/drafts")
    @shape.http.skip(draft)
    fn save(draft: Draft) -> str
}
```

## MCP

`shape.mcp` turns a service into tools for AI models such as Claude. The model sees your rules and `///` comments, and Shape checks what it sends.

It is built on Blood's own `mcp` package, which handles the MCP messages. Use that package directly for resources and prompts.

```blood
namespace example

@derive(shape.Schema)
pub struct NewUser {
    /// The full name.
    @shape.Str(min_len: 2)
    pub name: str
    @shape.Number(min: 18)
    pub age: u8
}

@derive(shape.mcp.Tools)
pub service Users {
    /// Create a user.
    fn create_user(user: NewUser) -> str
}

pub layer Live: Users {
    fn create_user(user: NewUser) -> str { "Welcome, ${user.name}" }
}

pub fn main() fails { shape.mcp.ServeError } {
    provide { std.sys.Host, Live, Users.Mcp.App } {
        shape.mcp.serve("users", "1.0.0")?
    }
}
```

This program is the MCP server. You do not start it yourself: the AI app does, and talks to it over standard input and output. So use `eprintln` for your own messages, never `println`.

Try a tool without an AI app:

```blood
provide { Live, Users.Mcp.App } {
    let good = shape.mcp.App.call("create_user", r#"{"name":"Ada","age":36}"#)
    assert !good.is_error()

    let bad = shape.mcp.App.call("create_user", r#"{"name":"A","age":36}"#)
    assert bad.is_error()       // the model gets the issues and can try again
}
```

### Install for MCP

Put this in `package.blood` and run `blood pkg lock`:

```blood
Package {
    name: "example"
    entry: "example.main"
    deps: [
        Dep { name: "shape", source: .Git { url: "https://github.com/bitblood/shape.git", tag: "v0.3.1", path: "pkg/shape" } }
        Dep {
            name: "shape.mcp"
            source: .Git { url: "https://github.com/bitblood/shape.git", tag: "v0.3.1", path: "pkg/shape/mcp" }
            caps: [.Stdio]
        }
    ]
    grants: [Grant { via: ["shape.mcp", "mcp.stdio"], source: .Blood, caps: [.Stdio] }]
}
```

In a workspace, move `grants` to `workspace.blood`.

### Add it to Claude Code

```sh
blood build . -o server
claude mcp add users -- "$PWD/server"
```

### Arguments, hints and errors

```blood
pub enum SearchError { NotFound }

impl shape.mcp.Message for SearchError {
    fn message(_e: Self) -> str { "No user has this id" }
}

@derive(shape.mcp.Tools)
pub service Search {
    /// Find a user by id.
    @shape.mcp.tool(title: "Find user", read_only: true)
    fn find_user(id: u64, language: Option<str>) -> str fails { SearchError }
}

pub layer SearchLive: Search {
    fn find_user(id: u64, _language: Option<str>) -> str fails { SearchError } {
        if id != 1 { fail .NotFound }
        "Ada"
    }
}
```

- **Arguments:** the model sends `{"id": 1}`. If a tool takes a single struct, the model sends its fields directly.
- **Results:** return text, a struct or any other JSON value.
- **Structured output:** add `output_schema: true` to `@shape.mcp.tool(...)` to publish the return type's JSON Schema as `outputSchema` and emit `structuredContent` (including arrays, numbers, booleans and objects) with a compact JSON text fallback. Add `validate_output: true` to check the return value against its Shape rules before returning.
- **Errors:** the model reads the `message`, so keep secrets out of it. For a quick error, use `shape.mcp.ToolError { message: "..." }`.
- **Hints:** `read_only` and `destructive` only inform the AI app. They do not stop a tool from changing data.

### One service for HTTP and MCP

Do you have a web API already? Then an AI model can use the same functions. Add `shape.mcp.Tools`, and give your error a status for HTTP and a message for MCP:

```blood
pub enum AccountError { NotFound }

impl http.Status for AccountError {
    fn status(_e: Self) -> u16 { 404 }
}

impl shape.mcp.Message for AccountError {
    fn message(_e: Self) -> str { "No account has this id" }
}

@derive(shape.http.Api, shape.mcp.Tools)
pub service Accounts {
    /// Change an account.
    @http.post(path: "/accounts/{id}")
    fn edit_account(id: u64, user: NewUser) -> str fails { AccountError }
}
```

Now there are two ways to call `edit_account`, with the same checks:

| Who | Sends |
|---|---|
| A website or app | `POST /accounts/7` with `{"name":"Ada","age":36}` |
| An AI model | `{"id":7,"user":{"name":"Ada","age":36}}` to the tool `edit_account` |

This does not start anything yet. Write two small programs: one that starts your HTTP server, and one that calls `shape.mcp.serve`.

Tools cannot take headers or cookies.

## Command line

`shape.cli` turns each function of a service into a command. It checks the arguments before calling your code and shows the rules in `--help`. It needs `.Env` to read arguments and environment variables and `.Stdio` to print results and errors.

To try it in a new project, run these commands from an empty folder. If you already installed the core library, run just the last command in your app's folder.

```sh
blood new example
cd example
blood pkg add github:bitblood/shape@v0.3.1 --path pkg/shape
blood pkg add github:bitblood/shape@v0.3.1 --name shape.cli --path pkg/shape/cli --caps Env,Stdio
```

Replace `main.blood` in `example` with this program.

```blood
namespace example

@derive(shape.cli.Args, shape.Schema)
pub struct NewUser {
    /// Full name
    @cli.Command(positional: true)
    @shape.Str(min_len: 2)
    pub name: str
    /// Age in years
    @shape.Number(min: 18)
    pub age: u8
}

/// Manage users.
@derive(shape.cli.App)
pub service Users {
    /// Add a user.
    fn add(user: NewUser) -> str

    /// Remove a user.
    fn remove(email: shape.Email, @cli.Command(short: "f") force: bool)
}

pub layer Live: Users {
    fn add(user: NewUser) -> str { "Welcome, ${user.name}" }
    fn remove(email: shape.Email, force: bool) {}
}

pub fn main() -> u8 {
    provide { std.sys.Host, Live, Users.Cli.App } {
        shape.cli.run("users", "1.0.0")
    }
}
```

Build and run it in `example`.

```sh
blood build . -o users
./users add Ada --age 36
```

```text
Welcome, Ada
```

Try `./users add A --age 16`. Both values fail validation, so the program prints the problems to standard error and exits with code 2.

```text
error: invalid value 'A' for '<NAME>': Must contain at least 2 characters
error: invalid value '16' for '--age <AGE>': Must be greater than or equal to 18

Usage: users add [OPTIONS] --age <AGE> <NAME>

For more information, try '--help'.
```

Run `./users add --help` to see the rules before entering any values.

```text
Add a user.

Usage: users add [OPTIONS] --age <AGE> <NAME>

Arguments:
  <NAME>  Full name [min length: 2]

Options:
      --age <AGE>  Age in years [min: 18]
  -h, --help       Print help
```

| You want | Write this |
|---|---|
| `Ada` instead of `--name Ada` | `@cli.Command(positional: true)` |
| `-f` as well as `--force` | `@cli.Command(short: "f")` |
| A value when the option is missing | `pub copies: u64 = 1` in a struct, `@cli.Command(default: "1")` on an argument |
| An option that can be left out | `Option<str>` |
| An option that can be repeated | `Vec<str>` |

Struct arguments contribute their fields directly. For example, `fn rename(user: NewUser, old_name: str)` adds `--old-name` alongside `<NAME>` and `--age`. Keep field names unique across the command, even when you change a flag with `long`. Each short flag, long flag and alias must also be unique.

Put required positional arguments first and a repeated positional argument last. Shape reserves `-h`, `--help`, `--help-all`, `-V` and `--version`. For a field called `version`, choose a different flag such as `@cli.Command(long: "target-version")`.

Return `str` for text or `shape.cli.Output` to choose the text and exit code. A function without a return value prints nothing. Other results print as JSON. To stop with an error, fail with `shape.cli.CommandError { message: "No such user" }`.

Use `@derive(shape.http.Api, shape.mcp.Tools, shape.cli.App)` to expose one service over HTTP, MCP and the command line.

### Without a service

Shape uses Blood's own `cli` package. For a struct, replace `@derive(cli.Command)` with `@derive(shape.cli.Args, shape.Schema)`. Keep your `@cli.Command` annotations and use `cli.run` or `cli.parse` as before.

```blood
let user = cli.parse<NewUser>(["Ada", "--age", "36"])?
assert user.age == 36
```

Nested argument structs share the same command line. Derive `shape.cli.Args` and `shape.Schema` on each one to show its rules in help. For a custom struct that implements `cli.Value` and reads a single value, give the field a spelling such as `@cli.Command(long: "id")`. For file paths, use `str`.

For subcommands without a service, keep `@derive(cli.Command)` on the enum.

## Config

`shape.config` validates settings loaded with Blood's `config` package and tells you which source supplied each bad value. It needs `Env` for environment variables and `Fs` for TOML and `.env` files.

Run these commands in your app's folder:

```sh
blood pkg add config --caps Env,Fs
blood pkg add github:bitblood/shape@v0.3.1 --name shape.config --path pkg/shape/config --caps Env,Fs
```

```blood
@derive(Copy, shape.config.Model, shape.Schema)
pub struct Settings {
    @config.Config(key: "broker.port", env: "PORT")
    @shape.Number(min: 1024)
    pub port: u16 = 8080
}

test "show which setting failed" {
    let loader = config.Loader.new()
        .with_defaults([("broker.port", "8080")])
        .with_override_pairs([("PORT", "80")])
    let result = try shape.config.load<Settings>(move loader)
    let .Err(shape.config.Error.Validation { issues, .. }) = result else { assert false; return }
    assert issues[0].issue.path == "/port"
    assert issues[0].origin == .Some(config.Origin.inline("override", "PORT"))
}
```

`shape.config.Model` derives Blood's `config.Config` and tracks the source of each field automatically. The decoder checks `PORT` first, then `broker.port`, then the struct default. Change `80` to `8443` and loading succeeds. To read `PORT` from the process environment, call `.with_env_keys(["PORT"])` on the loader.

Missing keys or parse failures return `shape.config.Error.Config`. Rule failures return `shape.config.Error.Validation`, where each entry's `origin` is `.None` if the value came from a struct default.

Already have a snapshot? Call `shape.config.decode<Settings>(snapshot)`. Pass `shape.Limits` to `load_with` or `decode_with` for custom limits. Use `shape.config.Text<shape.Url>` for formatted strings, `shape.config.Json<T>` for JSON values, and `shape.config.Secret` for secrets that display and serialize as `<REDACTED>`.

## JSON-RPC

`shape.jsonrpc` turns a Blood `service` into a validated JSON-RPC 2.0 handler with `@derive(shape.jsonrpc.Methods)`. It needs no extra permissions.

Run this in your app's folder:

```sh
blood pkg add github:bitblood/shape@v0.3.1 --name shape.jsonrpc --path pkg/shape/jsonrpc
```

```blood
@derive(shape.jsonrpc.Methods)
pub service Users {
    @shape.jsonrpc.method(name: "users.create")
    fn create(user: User) -> str
}

pub layer Live: Users {
    fn create(user: User) -> str { "Welcome, ${user.name}" }
}
```

Pass requests, notifications or batches to `shape.jsonrpc.handle_str`:

```blood
provide { Live, Users.JsonRpc.App } {
    let good = shape.jsonrpc.handle_str(
        r#"{"jsonrpc":"2.0","id":1,"method":"users.create","params":{"name":"Ada","age":36}}"#
    )
    assert good == .Some(r#"{"jsonrpc":"2.0","result":"Welcome, Ada","id":1}"#)

    let .Some(bad) = shape.jsonrpc.handle_str(
        r#"{"jsonrpc":"2.0","id":2,"method":"users.create","params":{"name":"A","age":36}}"#
    ) else { assert false; return }
    let err = std.json.Cursor.new(bad).field("error")?
    assert err.field("code")?.as_i64()? == -32602
    assert err.field("data")?.decode<shape.Error>()?.issues[0].path == "/name"

    // Notifications omit "id" and produce no reply, so handle_str returns .None.
    let note = shape.jsonrpc.handle_str(
        r#"{"jsonrpc":"2.0","method":"users.create","params":{"name":"Ada","age":36}}"#
    )
    assert note == .None
}
```

- **Parameters:** a single struct argument takes the whole `params` object. Multiple arguments use named keys such as `{"a":2,"b":3}`. Missing required arguments, duplicate keys or rule failures return `-32602` with a structured `shape.Error` in `data` before the method runs.
- **Errors:** implement `shape.jsonrpc.RpcError` for your own error types. Keep secrets out of the message and data.
- **Names:** omit `@shape.jsonrpc.method` to use the function name. Names starting with `rpc.` are reserved.

## gRPC

`shape.grpc` validates gRPC requests, responses and streams over Blood's `grpc` and `proto` packages. It needs `Clock`, `Fs`, `Net`, `Process`, `Random` and `Scheduler` for Blood's `grpc` transport.

For a new app, add these grants to `package.blood` (or to `workspace.blood` in a workspace). If your app already depends directly on `http`, keep its [HTTP grants](#install-for-http) instead.

```blood
grants: [
    Grant { via: ["grpc", "http"], source: .Blood, caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler] }
    Grant { via: ["grpc", "http", "schedule"], source: .Blood, caps: [.Clock] }
    Grant { via: ["grpc", "http", "tls"], source: .Blood, caps: [.Fs] }
    Grant { via: ["grpc", "http", "tls.io"], source: .Blood, caps: [.Fs, .Net] }
]
```

Run these commands in your app's folder. Add `blood pkg add proto` as well if you decode Protobuf payloads directly with `dispatch_unary` or `UnaryServer`.

```sh
blood pkg add grpc --caps Clock,Fs,Net,Process,Random,Scheduler
blood pkg add github:bitblood/shape@v0.3.1 --name shape.grpc --path pkg/shape/grpc --caps Clock,Fs,Net,Process,Random,Scheduler
```

Try a unary handler. Port `8080` reaches the handler; port `80` fails with `InvalidArgument` before the handler runs.

```blood
@derive(Copy, shape.Schema)
pub struct ListenRequest {
    @shape.Number(min: 1024)
    pub port: u16
}

test "validate a unary request" {
    let good = shape.grpc.handle_unary(ListenRequest { port: 8080 }) { move req => req.port }?
    assert good == 8080

    let bad = try shape.grpc.handle_unary(ListenRequest { port: 80 }) { move req => req.port }
    let .Err(status) = bad else { assert false; return }
    assert status.code is .InvalidArgument
    assert shape.grpc.issues_from_status(status)[0].path == "/port"
}
```

| You want | Use |
|---|---|
| Convert a `shape.Error` to `InvalidArgument` and back | `shape.grpc.to_status` / `shape.grpc.from_status` (typed `grpc.Status.Details` with `google.rpc.BadRequest` violations, truncated within 64 KiB) |
| Normalize and validate a unary request (and optionally the response as `Internal`) | `shape.grpc.handle_unary`, `dispatch_unary` or `UnaryServer` with `check_response` |
| Validate a generated Protobuf type without deriving `shape.Schema` | `shape.grpc.check_with` or `decode_and_check_with` |
| Validate a stream of messages | `StreamValidator` / `ValidatedSink` (indexed paths like `/2/topic`) or `ValidatedDecoder` (per-message paths like `/topic`) |

## Fields and types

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
let profile = shape.parse<Profile>(r#"{"name":"Ada"}"#)?
assert profile.bio == .None
assert profile.language == "en"
```

### Lists and nested structs

```blood
@derive(shape.Schema)
pub struct Team {
    @shape.List(min_items: 1, max_items: 10)
    pub members: Vec<User>
    @shape.List(unique_items: true)
    @shape.Str(min_len: 2)      // for each tag
    pub tags: Vec<str> = []
}
```

The path shows where the problem is. Counting starts at 0:

```blood
let raw = r#"{"members":[{"name":"Ada","age":36},{"name":"Bo","age":3}]}"#
let .Err(error) = try shape.parse<Team>(raw) else { return }
assert error.issues[0].path == "/members/1/age"
```

You can also read a list directly:

```blood
let users = shape.parse<Vec<User>>(r#"[{"name":"Ada","age":36}]"#)?
assert users.len() == 1
```

### Enums

```blood
@derive(shape.Schema)
@shape.Schema(tag: "kind", rename_all: "snake_case")
pub enum Contact {
    Anonymous,
    Email { pub address: shape.Email },
}
```

```blood
let contact = shape.parse<Contact>(r#"{"kind":"email","address":"ada@example.com"}"#)?
assert contact is .Email { .. }
```

### Reusable types

Write a rule once and use it in many structs. In JSON it is still plain text:

```blood
@derive(shape.Schema)
@shape.Schema(transparent)
pub struct Handle {
    @shape.Str(min_len: 3, starts_with: "@")
    pub value: str
}

@derive(shape.Schema)
pub struct Post {
    pub author: Handle
    pub mentions: Vec<Handle> = []
}
```

```blood
let post = shape.parse<Post>(r#"{"author":"@ada"}"#)?
assert post.author.value == "@ada"
```

### JSON names

```blood
@derive(shape.Schema)
@shape.Schema(rename_all: "camelCase", deny_unknown_fields)
pub struct Address {
    pub postal_code: str        // "postalCode" in JSON
    @shape.Schema(rename: "town", alias: "city")
    pub city_name: str          // writes "town", also reads "city"
}
```

```blood
let address = shape.parse<Address>(r#"{"postalCode":"1000","city":"Ljubljana"}"#)?
assert std.json.encode(address) == r#"{"postalCode":"1000","town":"Ljubljana"}"#
```

`deny_unknown_fields` refuses keys that are not in the struct. Without it, they are ignored.

### Partial updates

Use `std.FieldPatch` to tell "not sent" from "set to null":

```blood
@derive(shape.Schema)
pub struct EditProfile {
    pub bio: std.FieldPatch<str>
}
```

```blood
assert shape.parse<EditProfile>("{}")?.bio is .Unchanged
assert shape.parse<EditProfile>(r#"{"bio":null}"#)?.bio is .Clear
assert shape.parse<EditProfile>(r#"{"bio":"Hi"}"#)?.bio is .Set { .. }
```

## Your own checks

Write a function that returns `true` if the value is fine. Use it for one field or for the whole struct:

```blood
@derive(shape.Schema)
@shape.Schema(check: ends_after_start, message: "End must be after start")
pub struct Booking {
    @shape.Schema(check: is_open, message: "The studio is closed")
    pub room: str
    pub start: u8
    pub end: u8
}

pub fn is_open(room: str) -> bool { room != "studio" }
pub fn ends_after_start(booking: Booking) -> bool { booking.start < booking.end }
```

```blood
assert shape.is_valid(Booking { room: "kitchen", start: 9, end: 10 })
assert !shape.is_valid(Booking { room: "studio", start: 9, end: 10 })
assert !shape.is_valid(Booking { room: "kitchen", start: 10, end: 9 })
```

## Normalize and transform

Use `@shape.Str(trim: true)` to remove surrounding ASCII whitespace, `nfc: true` to normalize Unicode text to Canonical Composition (NFC), and optionally one ASCII case conversion (`to_lower: true` or `to_upper: true`). Already clean strings (and pure ASCII for `nfc`) need no allocation. These options work on strings and built-in format types, including optional values, patch values, list items and map values.

For custom changes, put `@shape.Schema(transform: my_fn)` on a struct field or a whole struct or enum. The function takes the value by `mut`. On an enum, put field normalizers inside a nested struct or transform the whole enum.

```blood
@derive(shape.Schema)
pub struct SignUp {
    @shape.Str(trim: true, to_lower: true)
    @shape.Schema(transform: strip_trailing_dot, check: is_allowed_domain, message: "Domain not allowed")
    pub email: shape.Email
    @shape.Str(trim: true, min_len: 2)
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
let from_json = shape.parse<SignUp>(r#"{"email":"  Ada@Example.COM. ","name":" Ada "}"#)?
assert from_json.email.value == "ada@example.com"
assert from_json.name == "Ada"

// In memory, validate() and shape.is_valid() stay read-only.
// Use shape.clean(move value) to normalize and validate, or shape.normalize(mut value) in place.
let raw = SignUp { email: shape.Email { value: "  Ada@Example.COM. " }, name: " Ada " }
let clean = shape.clean(move raw)?
assert clean.email.value == "ada@example.com"
```

`shape.parse`, `shape.parse_with`, `shape.config.load` / `decode`, `shape.grpc.clean` / `handle_unary` / `dispatch_unary`, and the generated HTTP, MCP, CLI and JSON-RPC handlers normalize before validation. Shape processes each field in declaration order. It normalizes nested models, trims text, changes ASCII case, normalizes Unicode NFC, then runs the field transform. Once all fields are ready, it runs the whole-model transform and validates the result.

Use `shape.cli.Args` for CLI records that need normalization. A standalone `cli.Value.read` checks a format immediately.

`Description.validate_json` checks the supplied JSON without running transforms. JSON Schema omits transforms, custom checks and text predicates such as `contains` and `not_blank`.

## Errors

```blood
let .Err(error) = try shape.parse<User>(r#"{"name":"A","age":36}"#) else { return }
let issue = error.issues[0]
assert issue.path == "/name"
assert issue.code == .MinLen
assert issue.message == "Must contain at least 2 characters"
```

Show the `message` to people. Use the `code` in your program, because messages can change.

An error is easy to send as JSON with `std.json.encode(error)`:

```json
{"issues":[{"path":"/name","code":"min_len","message":"Must contain at least 2 characters"}],"truncated":false}
```

## JSON Schema

```blood
let schema = shape.json_schema<User>()?
let text = std.json.encode(schema)
```

### Descriptions and examples

A `///` comment becomes the description of a field:

```blood
/// A person who can sign in.
@derive(shape.Schema)
@shape.Schema(title: "Account")
pub struct Account {
    /// The name on the profile page.
    @shape.Schema(examples: r#"["Ada", "Grace"]"#)
    pub name: str

    /// Use `name` instead.
    @shape.Schema(deprecated: true)
    pub nickname: Option<str>
}
```

The schema of `name` is now:

```json
{"type": "string", "description": "The name on the profile page.", "examples": ["Ada", "Grace"]}
```

Write `examples` as a JSON list. Shape does not check them against your rules.

Your [OpenAPI](#openapi) document includes them too.

### Schemas for AI models

For structured output. It keeps descriptions, but leaves out examples:

```blood
let schema = shape.json_schema_with<User>(.LlmStrict)?
```

Always read the answer with `shape.parse`. A schema does not include your own checks.

## Advanced

### Limits

Set a size limit when you read data from strangers:

```blood
let limits = shape.Limits { max_input_bytes: 4096 }
let user = shape.parse_with<User>(r#"{"name":"Ada","age":36}"#, limits)?
```

The default is 8 MiB.

### Models without a struct

For fields you only know when the program runs, such as a form that a user builds:

```blood
let form = shape.Model.record("app.Newsletter")
    .field(shape.Field.email("email"))
    .field(shape.Field.list("topics", .Str).max_items(3).optional())
    .build()?

assert form.is_valid_json(r#"{"email":"ada@example.com"}"#)
assert !form.is_valid_json(r#"{"email":"oops"}"#)
```

Or load a JSON Schema:

```blood
let positive = shape.Description.from_json_schema(r#"{"type":"integer","minimum":1}"#)?
assert positive.is_valid_json("5")
assert !positive.is_valid_json("0")
```

### Writing your own annotation

You can publish your own rules as a package. This one adds `@custom.Password`:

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

Use it like this:

```blood
@derive(shape.Schema, custom.Password)
pub struct Account {
    @custom.Password(min_len: 12, require_number: true)
    pub password: custom.PasswordStr
}
```

Always use the package's type for the field. On a plain `str`, a forgotten `custom.Password` in the derive means the rule is silently ignored.

## Coming from Pydantic

| Pydantic | Shape |
|---|---|
| `class User(BaseModel)` | `@derive(shape.Schema)` on a struct |
| `Field(min_length=2)`, `Field(ge=18)` | `@shape.Str(min_len: 2)`, `@shape.Number(min: 18)` |
| `User.model_validate_json(raw)` | `shape.parse<User>(raw)?` |
| `user.model_dump_json()` | `std.json.encode(user)` |
| `@field_validator`, `@model_validator` | `@shape.Schema(check: my_function)` |
| `Field(description="..")` | a `///` comment above the field |
| `Field(examples=["Ada"])` | `@shape.Schema(examples: r#"["Ada"]"#)` |
| `User.model_json_schema()` | `shape.json_schema<User>()?` |

- Creating a struct does not check it. Call `validate()`.
- Types are not converted: `"18"` is not a number.

## Contribute

You need [mise](https://mise.jdx.dev/) and Clang 16 or newer.

```sh
mise trust
mise run setup   # once
mise run gate    # run all checks and tests
```

## License

[Apache License 2.0](LICENSE)
