[← Back to README](../README.md) · Previous: [Explicit Staged Migrations](migrations.md) · [Schemas & Validation](schemas-and-validation.md)

# Protocol & App Adapters

Each adapter is a separate package. Start with one transport. A typed request is normalized and validated before your handler runs. A checked response is validated as returned, so perform any cleanup in the handler.

| Adapter | Invalid input | Output behavior |
|---|---|---|
| HTTP | Shape validation returns `422` | Invalid typed JSON response returns `500` |
| MCP | Tool error with issues | `output_schema: true` checks the result before sending it |
| gRPC | `InvalidArgument` | Checked handler returns `Internal` for invalid output |
| CLI | Argument errors, exit code `2` | Prints text or JSON |
| Config | Decode error or issues with source origins | Returns cleaned settings |
| JSON-RPC | `-32602` for invalid parameters | Notifications have no reply |

**Run the examples from source.** [Create the example workspace](../README.md#run-the-guides-from-a-checkout) and stay in `pkg/example`. Use a fresh example for each adapter because several declare a service named `Users`. Unless a section says otherwise, put its Blood examples in `guide_tests.blood` in order. Run `blood test -k "guide:"` to check them locally. These tests need no live services. Let Blood choose the test engine. The in-memory HTTP test needs native execution.

**Using a release?** The expandable install instructions are for standalone apps with the published `v0.4.0` packages on Blood `0.0.28`. Match all Shape packages to one revision.

## Contents

- [HTTP (`shape.http`)](#http-shapehttp)
- [MCP (`shape.mcp`)](#mcp-shapemcp)
- [gRPC (`shape.grpc`)](#grpc-shapegrpc)
- [Command line (`shape.cli`)](#command-line-shapecli)
- [Config (`shape.config`)](#config-shapeconfig)
- [JSON-RPC (`shape.jsonrpc`)](#json-rpc-shapejsonrpc)

---

## HTTP (`shape.http`)

`shape.http` checks requests before they reach your code. A Shape validation failure returns `422` with the handler parameter name, issues and a truncation flag in `shape.http.ValidationError`. Transport limits apply first. Blood’s default HTTP/1 body limit is 1 MiB and exceeding it returns `413`. If you raise that limit, Shape still caps checked JSON bodies at 8 MiB.

It works with Blood's own `http` package. Keep your `@http.get`, `@http.post`, and other annotations, and replace `@derive(http.Api)` with `@derive(shape.http.Api)`.

### Install for HTTP

```sh
blood pkg add http --caps Clock,Fs,Net,Process,Random,Scheduler
blood pkg add ../shape/http --caps Clock,Fs,Net,Process,Random,Scheduler
```

<details>
<summary>Install HTTP in a standalone app using the release</summary>

HTTP needs transport and scheduler capabilities. Put this in `package.blood` and run `blood pkg lock`:

```blood
Package {
    name: "example"
    deps: [
        Dep { name: "shape", source: .Git { url: "https://github.com/bitblood/shape.git", tag: "v0.4.0", path: "pkg/shape" } }
        Dep {
            name: "shape.http"
            source: .Git { url: "https://github.com/bitblood/shape.git", tag: "v0.4.0", path: "pkg/shape/http" }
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

</details>

### Validated HTTP service

```blood
namespace example

@derive(shape.Schema)
pub struct User {
    @shape.str(min_len: 2)
    pub name: str
    @shape.number(min: 18)
    pub age: u8
}

@derive(shape.http.Api)
pub service Users {
    @http.post(path: "/users", status: 201)
    fn create(body: User) -> str

    @http.get(path: "/users/{id}")
    fn find(id: u8) -> User
}

pub layer Live: Users {
    fn create(body: User) -> str { "Welcome, ${body.name}" }
    fn find(id: u8) -> User {
        User { name: "Ada", age: if id == 1 { 36 } else { 16 } }
    }
}
```

The second lookup deliberately returns a user aged 16. The response fails the same rule as a request would. Test both cases without starting a server.

```blood
test "guide: check HTTP requests and replies" {
    provide { Live, Users.Http.App } {
        let good = http.call_req(http.TestReq.post("/users").body_json(r#"{"name":"Ada","age":36}"#))
        assert good.status == 201
        assert good.body_text()? == "Welcome, Ada"

        let bad = http.call_req(http.TestReq.post("/users").body_json(r#"{"name":"A","age":36}"#))
        assert bad.status == 422
        assert bad.json<shape.http.ValidationError>()?.issues[0].path == "/name"

        assert http.call_req(http.TestReq.get("/users/1")).status == 200
        assert http.call_req(http.TestReq.get("/users/2")).status == 500
    }
}
```

### Paths, queries, forms, and headers

```blood
@derive(http.ParamValue, shape.Schema)
@shape.Schema(transparent)
pub struct Username {
    @shape.str(min_len: 3)
    pub value: str
}

@derive(http.Query, shape.Schema)
pub struct Page {
    @shape.number(min: 1, max: 100)
    pub limit: u64 = 20
}

@derive(http.Query, shape.Schema)
pub struct Login {
    pub user: Username
    @shape.str(min_len: 8)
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

To rename a field of a query or form, write both `@http.Query(name: "q")` and `@shape.field(name: "q")`.

### OpenAPI and checked responses

```blood
test "guide: generate OpenAPI" {
    let document = std.json.encode(Users.Http.openapi()?)
    assert document.contains("application/json") && document.contains("minLength")
}
```

Tools such as Swagger UI can read this document. It includes your rules, [descriptions and examples](schemas-and-validation.md#descriptions-examples-and-json-schema), and typed success response schemas (`application/json` component schemas, `text/plain`, `application/octet-stream`, and empty `204` responses). Mounted multi-version services (such as `/v1/users` and `/v2/users`) publish separate component schemas without name collisions.

Typed JSON replies (`T` and `http.With<T>`) are validated read-only against their Shape rules before committing. If a handler returns an invalid value, Shape replies with a safe `500` and does not leak the invalid payload.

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

---

## MCP (`shape.mcp`)

`shape.mcp` turns a Blood `service` into tools for AI models such as Claude. The model sees your rules and `///` comments, and Shape checks what it sends.

It is built on Blood's own `mcp` package, which handles MCP messages. Use that package directly for resources and prompts.

### Install for MCP

```sh
blood pkg add ../shape/mcp --caps Stdio
```

<details>
<summary>Install the released MCP adapter (Blood 0.0.28)</summary>

Put this in `package.blood` and run `blood pkg lock`:

```blood
Package {
    name: "example"
    entry: "example.main"
    caps: [.Stdio]
    deps: [
        Dep { name: "shape", source: .Git { url: "https://github.com/bitblood/shape.git", tag: "v0.4.0", path: "pkg/shape" } }
        Dep {
            name: "shape.mcp"
            source: .Git { url: "https://github.com/bitblood/shape.git", tag: "v0.4.0", path: "pkg/shape/mcp" }
            caps: [.Stdio]
        }
    ]
    grants: [
        Grant { via: ["shape.mcp", "mcp.stdio"], source: .Blood, caps: [.Stdio] }
    ]
}
```

In a workspace, move `grants` to `workspace.blood`.

</details>

### MCP tool server

Replace `main.blood` with this program. The tool returns the validated user as an object, so the client can use the published schema.

```blood
namespace example

@derive(shape.Schema)
pub struct NewUser {
    /// The full name.
    @shape.str(min_len: 2)
    pub name: str
    @shape.number(min: 18)
    pub age: u8
}

@derive(shape.mcp.Tools)
pub service Users {
    /// Create a user.
    @shape.mcp.tool(output_schema: true)
    fn create_user(user: NewUser) -> NewUser
}

pub layer Live: Users {
    fn create_user(user: NewUser) -> NewUser { user.clone() }
}

pub fn main() fails { shape.mcp.ServeError } {
    provide { std.sys.Host, Live, Users.Mcp.App } {
        shape.mcp.serve("users", "1.0.0")?
    }
}
```

The AI app starts the server and talks to it over standard input and output. Use `eprintln` for your own messages, never `println`.

Append this test to `main.blood`. Run `blood test -k "guide:"` to call the tool without an AI app.

```blood
test "guide: call an MCP tool" {
    provide { Live, Users.Mcp.App } {
        let good = shape.mcp.App.call("create_user", r#"{"name":"Ada","age":36}"#)
        assert !good.is_error() && good.structured.is_some()

        let bad = shape.mcp.App.call("create_user", r#"{"name":"A","age":36}"#)
        assert bad.is_error()       // the model gets the issues and can try again
    }
}
```

### Add it to Claude Code

```sh
blood build . -o server
claude mcp add users -- "$PWD/server"
```

### Arguments, hints, structured output, and errors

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
- **Results:** return text, a struct, or any other JSON value.
- With `output_schema: true` Shape publishes `outputSchema`, validates the return value, and sends `structuredContent` with a compact JSON text fallback. An invalid reply becomes a tool error without structured content. Validation messages can be visible to the client.
- Use an object result for clients across protocol versions. Blood can transport arrays, scalars and explicit `null` too. Check that the client accepts the shape you publish.
- Use `validate_output: true` alone to check a reply without publishing a schema. Combining `output_schema: true` with `validate_output: false` is a compile error.
- **Errors:** the model reads the `message`, so keep secrets out of it. For a quick error, use `shape.mcp.ToolError { message: "..." }`.
- **Hints:** `read_only` and `destructive` only inform the AI app. They do not stop a tool from changing data.

### One service for HTTP and MCP

For this optional example, install the [HTTP dependencies](#install-for-http) alongside MCP. Keep `NewUser` above and give your error both an HTTP status and an MCP message.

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

Write two small entry points: one that starts your HTTP server, and one that calls `shape.mcp.serve`. Tools cannot take HTTP headers or cookies.

---

## gRPC (`shape.grpc`)

`shape.grpc` validates unary calls and server, client and bidirectional streams over Blood's `grpc` and `proto` packages. It needs `Clock`, `Fs`, `Net`, `Process`, `Random`, and `Scheduler` for Blood's `grpc` transport.

### Install for gRPC

```sh
blood pkg add grpc --caps Clock,Fs,Net,Process,Random,Scheduler
blood pkg add ../shape/grpc --caps Clock,Fs,Net,Process,Random,Scheduler
```

<details>
<summary>Install gRPC in a standalone app using the release</summary>

For a new app, add these grants to `package.blood` (or to `workspace.blood` in a workspace). If your app already depends directly on `http`, keep its [HTTP grants](#install-for-http) instead:

```blood
grants: [
    Grant { via: ["grpc", "http"], source: .Blood, caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler] }
    Grant { via: ["grpc", "http", "schedule"], source: .Blood, caps: [.Clock] }
    Grant { via: ["grpc", "http", "tls"], source: .Blood, caps: [.Fs] }
    Grant { via: ["grpc", "http", "tls.io"], source: .Blood, caps: [.Fs, .Net] }
]
```

Run these commands in your app's folder (add `blood pkg add proto` if you decode Protobuf payloads directly with `dispatch_unary` or `UnaryServer`):

```sh
blood pkg add grpc --caps Clock,Fs,Net,Process,Random,Scheduler
blood pkg add github:bitblood/shape@v0.4.0 --name shape.grpc --path pkg/shape/grpc --caps Clock,Fs,Net,Process,Random,Scheduler
```

</details>

### Unary validation and streaming

Port `8080` reaches the handler. Port `80` fails with `InvalidArgument` before the handler runs. The checked variant also catches a handler returning port `80`.

```blood
namespace example

@derive(Copy, shape.Schema)
pub struct ListenRequest {
    @shape.number(min: 1024)
    pub port: u16
}

test "guide: validate a unary request" {
    let good = shape.grpc.handle_unary(ListenRequest { port: 8080 }) { move req => req.port }?
    assert good == 8080

    let bad = try shape.grpc.handle_unary(ListenRequest { port: 80 }) { move req => req.port }
    let .Err(status) = bad else { assert false; return }
    assert status.code is .InvalidArgument
    assert shape.grpc.issues_from_status(status)[0].path == "/port"

    let bad_reply = try shape.grpc.handle_unary_checked(ListenRequest { port: 8080 }) {
        move _ => ListenRequest { port: 80 }
    }
    assert bad_reply is .Err(grpc.Status { code: .Internal, .. })
}
```

| You want | Use |
|---|---|
| Convert a `shape.Error` to `InvalidArgument` and back | `shape.grpc.to_status` / `shape.grpc.from_status` (typed `grpc.Status.Details` with `google.rpc.BadRequest` violations, bounded within a 64 KiB details cap) |
| Normalize and validate requests, then check replies read-only in the checked variants | `shape.grpc.handle_unary` / `handle_unary_checked`, `dispatch_unary` / `dispatch_unary_checked`, or `UnaryServer` (`validate_request` / `validate_response`) |
| Validate a generated Protobuf type without deriving `shape.Schema` | `shape.grpc.check_with`, `decode_and_check_with`, `handle_unary_with_checked`, or `dispatch_unary_with_checked` |
| Validate unary, server, client, or bidirectional streams (all 4 modes) | `StreamValidator` (`clean`, `decode_and_clean`, `check_response`) and `ValidatedSink` (indexed paths like `/2/topic`, preserving already-delivered messages before failing late invalid input as `InvalidArgument` or output as `Internal`), or `ValidatedDecoder` on the client (per-message paths like `/topic`) |

---

## Command line (`shape.cli`)

`shape.cli` turns each function of a service into a command. It checks arguments before calling your code and shows the rules in `--help`. It needs `.Env` to read arguments and environment variables and `.Stdio` to print results and errors.

### Install for CLI

```sh
blood pkg add ../shape/cli --caps Env,Stdio
```

<details>
<summary>Install CLI in a standalone app using the release</summary>

Run this after installing the core package in your app.

```sh
blood pkg add github:bitblood/shape@v0.4.0 --name shape.cli --path pkg/shape/cli --caps Env,Stdio
```

</details>

### CLI service example

Replace `main.blood` with this program.

```blood
namespace example

@derive(shape.cli.Args, shape.Schema)
pub struct NewUser {
    /// Full name
    @cli.Command(positional: true)
    @shape.str(min_len: 2)
    pub name: str
    /// Age in years
    @shape.number(min: 18)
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

Build and run it from `pkg/example`.

```sh
blood build . -o users
./users add Ada --age 36
```

```text
Welcome, Ada
```

Try `./users add A --age 16`. Both values fail validation, so the program prints the problems to standard error and exits with code 2:

```text
error: invalid value 'A' for '<NAME>': Must contain at least 2 characters
error: invalid value '16' for '--age <AGE>': Must be greater than or equal to 18

Usage: users add [OPTIONS] --age <AGE> <NAME>

For more information, try '--help'.
```

Run `./users add --help` to see the rules before entering any values:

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

Struct arguments contribute their fields directly. For example, `fn rename(user: NewUser, old_name: str)` adds `--old-name` alongside `<NAME>` and `--age`. Keep field names unique across the command, even when you change a flag with `long`. Each short flag, long flag, and alias must also be unique.

Put required positional arguments first and a repeated positional argument last. Shape reserves `-h`, `--help`, `--help-all`, `-V`, and `--version`. For a field called `version`, choose a different flag such as `@cli.Command(long: "target-version")`.

Return `str` for text or `shape.cli.Output` to choose the text and exit code. A function without a return value prints nothing. Other results print as JSON. To stop with an error, fail with `shape.cli.CommandError { message: "No such user" }`.

Use `@derive(shape.http.Api, shape.mcp.Tools, shape.cli.App)` to expose one service over HTTP, MCP, and the command line.

### Without a service

Shape uses Blood's own `cli` package. For a struct, replace `@derive(cli.Command)` with `@derive(shape.cli.Args, shape.Schema)`. Keep your `@cli.Command` annotations. Append this test to the CLI example to try `cli.parse` directly.

```blood
test "guide: parse CLI arguments" {
    let user = cli.parse<NewUser>(["Ada", "--age", "36"])?
    assert user.age == 36
}
```

Nested argument structs share the same command line. Derive `shape.cli.Args` and `shape.Schema` on each one to show its rules in help. For a custom struct that implements `cli.Value` and reads a single value, give the field a spelling such as `@cli.Command(long: "id")`. For file paths, use `str`. For subcommands without a service, keep `@derive(cli.Command)` on the enum.

---

## Config (`shape.config`)

`shape.config` validates settings loaded with Blood's `config` package and tells you which source supplied each bad value. It needs `Env` for environment variables and `Fs` for TOML and `.env` files.

### Install for Config

```sh
blood pkg add config --caps Env,Fs
blood pkg add ../shape/config --caps Env,Fs
```

<details>
<summary>Install Config in a standalone app using the release</summary>

Run these commands in your app's folder:

```sh
blood pkg add config --caps Env,Fs
blood pkg add github:bitblood/shape@v0.4.0 --name shape.config --path pkg/shape/config --caps Env,Fs
```

</details>

### Validating config with source origins

```blood
namespace example

@derive(Copy, shape.config.Model, shape.Schema)
pub struct Settings {
    @config.Config(key: "broker.port", env: "PORT")
    @shape.number(min: 1024)
    pub port: u16 = 8080
}

test "guide: show which setting failed" {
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

---

## JSON-RPC (`shape.jsonrpc`)

`shape.jsonrpc` turns a Blood `service` into a validated JSON-RPC 2.0 handler with `@derive(shape.jsonrpc.Methods)`. It needs no extra permissions (`caps: []`).

### Install for JSON-RPC

```sh
blood pkg add ../shape/jsonrpc
```

<details>
<summary>Install JSON-RPC in a standalone app using the release</summary>

Run this in your app's folder:

```sh
blood pkg add github:bitblood/shape@v0.4.0 --name shape.jsonrpc --path pkg/shape/jsonrpc
```

</details>

### Validated JSON-RPC service

```blood
namespace example

@derive(shape.Schema)
pub struct User {
    @shape.str(min_len: 2)
    pub name: str
    @shape.number(min: 18)
    pub age: u8
}

@derive(shape.jsonrpc.Methods)
pub service Users {
    @shape.jsonrpc.method(name: "users.create")
    fn create(user: User) -> str
}

pub layer Live: Users {
    fn create(user: User) -> str { "Welcome, ${user.name}" }
}
```

Pass requests, notifications, or batches to `shape.jsonrpc.handle_str` (or `handle_bytes` / `handle_into`):

```blood
test "guide: check JSON-RPC requests" {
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
}
```

- **Parameters:** a single struct argument takes the whole `params` object. Multiple arguments use named keys such as `{"a":2,"b":3}`. Missing required arguments, duplicate keys, or rule failures return `-32602` with a structured `shape.Error` in `data` before the method runs.
- **Errors:** implement `shape.jsonrpc.RpcError` for your own error types. Keep secrets out of the message and data.
- **Names:** omit `@shape.jsonrpc.method` to use the function name. Names starting with `rpc.` are reserved.

---

[← Explicit Staged Migrations](migrations.md) · [README](../README.md) · [Schemas & Validation →](schemas-and-validation.md)
