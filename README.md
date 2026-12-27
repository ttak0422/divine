# divine

## Agent skill

The [divine skill](skills/divine/SKILL.md) teaches agents to configure Neovim
in a consuming flake. It includes a [runnable example](skills/divine/assets/flake.nix)
with a [Telescope configuration and first-use checks](skills/divine/assets/configuration.nix).

This checkout links the skill under `.agents/skills/divine`. For another project,
copy the entire `skills/divine` directory from the pinned divine revision into
that project's `.agents/skills/` directory. To keep a user-wide copy in sync
with a Home Manager flake that receives `inputs`, use the pinned source directly.

```nix
home.file.".agents/skills/divine".source = "${inputs.divine}/skills/divine";
```

In a new Codex session, try `$divine Add Telescope to my existing configuration
and verify that the first :Telescope completion loads it.`

## Development

```sh
nix develop
make test
nix flake check --print-build-logs
prek run --all-files
```

`make test` runs the Nix, Lua and graph-viewer suites. `nix flake check` also
runs generated-HTML, bundle and real-plugin integration checks; `--no-build` only evaluates check definitions.
`nix fmt` runs the formatting and lint checks.

See the [contribution guide](CONTRIBUTING.md) for contribution formats and the
[implementation guidelines](docs/contributing.md) for coding and test
conventions.
See [ADR 0006](docs/adr/0006-use-nix-unit.md) and
[ADR 0007](docs/adr/0007-use-mini-test.md) for the test-method decisions.

## Documentation

- [Design requirements](docs/design.md)
- [Cartridges, documentation and checks](docs/cartridges.md)
- [Offline dependency graph](docs/graph.md)
- [Dependency resolution](docs/resolution.md)
- [Nix type reference](docs/nix-types.md)
- [Architecture decisions](docs/adr/README.md)
- [Planned work](TODO.md)
- [Remaining policy reviews](docs/proposals/README.md)
