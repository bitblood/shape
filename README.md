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

## Release

Once: allow GitHub Actions to create pull requests (Settings > Actions > General, first in the organization, then in the repository). Then require the `gate` check on the default branch.

After that, a release PR lists every merged PR since the last version. Add `release:patch`, `release:minor` or `release:major` to choose the version, then merge it to publish. To turn releases off, run `gh workflow disable release.yml`.

## Update from the template

```sh
uvx copier update --defaults
```

This changes the shared skills, workflows and `AGENTS.md`. It never touches your code, README, manifests, `mise.toml`, `bandage.toml` or `blood-lint.json`.

## License

[Apache License 2.0](LICENSE)
