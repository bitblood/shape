![Shape — Schemas, codecs & evolution for Blood](assets/banner.jpg)

# Shape

Shape checks Blood values against rules on your structs and enums. A single model can validate requests, report which fields failed and generate JSON Schema. This checkout also supports [binary messages](docs/wire-codec.md), [fixed byte layouts](docs/physical-layouts.md) and [schema migrations](docs/migrations.md).

## Quick start

With Blood `0.0.28` and Clang 16 or newer, run these commands from a new folder. In an existing app, run just the last command next to `package.blood`. The core package has no external dependencies and needs no permissions (`caps: []`).

```sh
blood new example
cd example
blood pkg add github:bitblood/shape@v0.3.1 --path pkg/shape
```

Replace `main.blood` with this program. The `shape.Email` type supplies the rule. Calling `validate()` checks the value you built.

```blood
namespace example

@derive(shape.Schema)
pub struct Member {
    pub email: shape.Email
}

pub fn main() {
    provide { std.sys.Host } {
        let member = Member { email: shape.Email { value: "ada" } }
        match (try member.validate()) {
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

Run `blood run`. The path tells you which field to fix.

```text
/email: Must be a valid email address
```

Change `"ada"` to `"ada@example.com"` and run it again. It prints `Looks good`. For incoming JSON, `shape.parse<Member>(raw)?` decodes, normalizes and validates in one call.

## Documentation

**Choose the matching version.** The quick start works with both the [published release](https://github.com/bitblood/shape/blob/v0.3.1/README.md) and this checkout. The guides below cover the development API. If Blood reports that `shape.str` is unbound, check your installed revision. Shape `0.3.1` uses `@shape.Str(min_len: 2)` and `@shape.Number(min: 18)`. This checkout uses `@shape.str(min_len: 2)` and `@shape.number(min: 18)` and adds the binary and evolution APIs.

| I want to… | Start here |
|---|---|
| Check JSON, clean text or explain a bad field | [Schemas and validation](docs/schemas-and-validation.md) |
| Use a model in HTTP, MCP, gRPC, CLI, config or JSON-RPC | [Adapters](docs/adapters.md) |
| Send binary messages and keep fields an older reader doesn’t recognize | [Wire codec](docs/wire-codec.md) |
| Read an existing file header or a fixed-size packet | [Physical layouts](docs/physical-layouts.md) |
| Find out whether an old client can read a new response | [Compatibility and versioning](docs/compatibility-and-versioning.md) |
| Convert existing records and publish a verified result | [Migrations](docs/migrations.md) |

### Run the guides from a checkout

From the repository root, copy the workspace into a temporary directory. This uses the source on disk, including unpublished changes, and leaves your checkout untouched.

```sh
work=$(mktemp -d)
cp -R pkg workspace.blood package.lock "$work/"
cd "$work"
blood new pkg/example
cd pkg/example
blood pkg add ../shape
```

Stay in `pkg/example`. Follow each guide’s file instructions and start fresh for the next guide. Use `blood run` for programs and `blood test -k "guide:"` for tests. A passing test prints a summary.

## Packages & capabilities

Install only the adapters you use. The [adapter guide](docs/adapters.md) shows the required grants and examples for each package. Check the [MCP version note](docs/adapters.md#install-for-mcp) if you use the released adapter.

| Package | Path | Purpose | Required `caps` |
|---|---|---|---|
| `shape` | `pkg/shape` | Schemas, validation, JSON Schema, wire codec, physical layouts, compatibility, migrations | `[]` |
| `shape.http` | `pkg/shape/http` | Validated HTTP APIs, OpenAPI generation, and checked JSON responses | `[.Clock, .Fs, .Net, .Process, .Random, .Scheduler]` |
| `shape.mcp` | `pkg/shape/mcp` | Validated MCP tools with bound `output_schema` and `structuredContent` | `[.Stdio]` |
| `shape.grpc` | `pkg/shape/grpc` | Unary and streaming gRPC validation with typed status details | `[.Clock, .Fs, .Net, .Process, .Random, .Scheduler]` |
| `shape.cli` | `pkg/shape/cli` | Validated CLI apps and argument structs with rule-annotated `--help` | `[.Env, .Stdio]` |
| `shape.config` | `pkg/shape/config` | Validated configuration loading with per-field source origin tracking | `[.Env, .Fs]` |
| `shape.jsonrpc` | `pkg/shape/jsonrpc` | Validated JSON-RPC 2.0 services, batches, and structured `-32602` errors | `[]` |

## Use with a coding agent

Claude Code, Codex, Cursor, and other agents can learn Shape from [our skill](skills/shape/SKILL.md). To install it, run this from your project.

```sh
npx skills add bitblood/shape --skill shape
```

Then try *“Check the sign-up form with Shape.”*

## Contributing

From the repository root with [mise](https://mise.jdx.dev/) and Clang 16 or newer, run the following commands.

```sh
mise trust
mise run setup   # once
mise run gate    # workspace checks and tests
mise run test-docs   # run the guide examples in a temporary workspace
```

## Status & License

> Shape and Blood are at an early stage. APIs and wire details can still change between releases.

Licensed under the [Apache License 2.0](LICENSE).
