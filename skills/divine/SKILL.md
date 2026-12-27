---
name: divine
description: Configure Neovim with ttak0422/divine in a Nix flake. Use when adding or migrating plugins, composing cartridges, debugging startup or lazy loading, or building and testing a divine bundle, documentation or dependency graph.
---

# Configure Neovim with divine

Nix resolves the plugin graph and compiles a load plan. Neovim runs the plan
with divine's Lua runtime and native optional packages. A change to a plugin,
its dependencies or its triggers belongs in the consuming configuration.

## Locate the user's configuration

- In an existing project, find the divine input, its pin in `flake.lock`, and the
  call to `mkBundle`. Follow its `configuration` imports to the plugin being
  changed. Keep the project's output names, package set and lock unless the task
  requires an update. The API is provisional. Check the pinned revision's guides
  if its interface differs from this skill.
- To add divine to an existing flake, adapt the input and per-system outputs
  in [flake.nix](assets/flake.nix). Pass the same configuration to each builder.
  Build the runtime with `divine.lib.mkBundle { inherit pkgs configuration; }`.
- For a new flake, copy [flake.nix](assets/flake.nix) and
  [configuration.nix](assets/configuration.nix) together into an empty directory.
  The example follows divine's nixpkgs and tests deferred Telescope. Adapt the
  example to the requested plugins. In a Git flake, make new Nix files visible
  to Git before evaluation.
- Leave the generated `init.lua`, `plan.lua` and `pack/divine/opt` tree intact.
  Check for duplicate installs in Neovim wrappers.

## Choose the declaration

For everyday plugins, start with a package or a detailed definition in the
root configuration. Here `pkgs` is the consumer's package set.

```nix
{
  startupConfig = # lua
    ''
      vim.g.mapleader = " "
    '';
  plugins = [
    pkgs.vimPlugins.vim-repeat
    {
      plugin = pkgs.vimPlugins.mini-pairs;
      config = # lua
        ''
          require("mini.pairs").setup({})
        '';
    }
  ];
}
```

- Use `startupConfig` for common Lua, `preConfig` for settings needed before
  plugin scripts, and `config` for setup after loading. Lua fields accept source
  text or a file path. Put user runtime trees in `runtimePaths = [ ./runtime ];`.
- Declare every plugin prerequisite in `dependPlugins`, even when nixpkgs lists
  it. Dependencies accept the same forms as roots. Put executable tools in
  `extraPackages` at either level. All collected tools enter PATH at startup.
- Loading defaults to startup, including dependencies. For deferral set
  `lazy = true;` and choose the user's first action as the trigger. A trigger
  alone does not defer loading. A deferred prerequisite can still be pulled in
  by a startup plugin. Leave a deferred dependency triggerless when only its
  dependents should request it.
- A cartridge is a Nix file returning related definitions. After importing
  `pickers = import ./pickers.nix { inherit pkgs; };`, include the desired
  definitions, e.g. `plugins = [ pickers.telescope ];`. A package reference
  alone carries none of the cartridge's Lua, docs or tests.
- See [Loading and troubleshooting](references/loading.md) for trigger syntax,
  first-action behavior, repeated declarations, cycles and ordered groups.

## Verify the requested behavior

Use the project's existing outputs. For the starter, run these from its root.

```sh
nix flake check --print-build-logs
bundle=$(nix build --no-link --print-out-paths .#default)
```

The bundle is a directory. For interactive checks, run an installed Neovim
with `nvim -u "$bundle/init.lua"`. For automation, follow the headless check in
[configuration.nix](assets/configuration.nix). Start a fresh editor for each
trigger, check the initial state, perform the first action and assert a visible
effect. A command stub can satisfy `exists(':Name')`. Calling `require` too early
can mask a broken command trigger.

Keep `doc` (Markdown) and `tests.<unique-name>` beside the definition. A test is
a Nix function requesting any of `{ pkgs, bundle, neovim }` and returning a
derivation. The default `neovim` argument wraps the generated init. Export
`divine.lib.mkChecks { inherit pkgs configuration bundle; }` under the system's
`checks`. Report which checks ran. `nix flake check --no-build` only evaluates.

Use `divine.lib.mkDocs { inherit pkgs configuration; }` for Markdown and
`divine.lib.mkGraph { inherit pkgs configuration; }` for offline HTML. The starter
exports both via `nix build --no-link --print-out-paths .#documentation .#graph`.
These files can expose store paths and user documentation. A graph build alone
does not exercise the runtime.
