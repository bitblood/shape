# shape

`shape.greeting(" Ada ")` returns `.Some("Hello, Ada!")`. A blank name returns `.None`.

## Install

Once a version is released, run this in your app's folder:

```sh
blood pkg add https://github.com/bitblood/shape.git --tag v0.1.0 --name shape --path pkg/shape
```

## Develop

You need [mise](https://mise.jdx.dev/) and Clang 16+. mise installs the rest.

```sh
mise trust
mise run setup   # get dependencies, the official Blood skill and the pre-commit hook
mise run gate    # check, lint, Bandage, tests
```

Add your own commands to `mise.toml`. Coding agents start from [AGENTS.md](AGENTS.md).

## License

[Apache License 2.0](LICENSE)
