# Loading and troubleshooting

## Select the first action

Set `lazy = true;` on the definition. Each condition accepts one value or a
list. Any matching trigger can load the target. Give a command or key a single
owner and make sure the plugin or its `config` installs the real action.

| User action | Field in a Nix definition | What to test in a fresh Neovim |
| --- | --- | --- |
| Run or complete a command | `onCommands = "Telescope";` | Use the full name without a colon or arguments. Completion can itself load the plugin. |
| Import a Lua module | `onModules = "telescope";` | Require `telescope.builtin`. A prefix matches the exact name and dotted children. |
| Open a matching filetype | `onFiletypes = [ "lua" "nix" ];` | Check an initial buffer and a later buffer. Matching is exact. FileType replay can repeat existing handlers. |
| Enter insert mode | `onEvents = "InsertEnter";` | Verify the first event reaches the plugin. Use native Neovim event names supported by the pinned compiler and editor. |
| Press a mapping | `onKeys = { lhs = "<leader>ff"; mode = "n"; };` | Set the leader in `startupConfig`. Exercise the first keypress and the next one. |

For example, to load on a key, add both the trigger and the mapping to
Telescope's definition. Keep its existing setup in the same callback.

```nix
{
  onKeys = "<leader>ff";
  config = # lua
    ''
      require("telescope").setup({ defaults = { prompt_prefix = "Find> " } })
      vim.keymap.set("n", "<leader>ff", require("telescope.builtin").find_files)
    '';
}
```

A key string defaults to normal mode. Use one of `n`, `i`, `x`, `s`, `o`, `t`
per record. Operator-pending loads run under textlock. Load at startup if
plugin initialization must edit buffers, move the cursor or switch windows.

For ordinary event replay, handlers need a named augroup with no existing
handler for that event before loading. Ungrouped handlers miss that first
replay. FileType has its own global replay behavior.

## Resolve a configuration conflict

- Match single plugins by package output path. Register a full definition once
  and refer to its `.plugin` in other `dependPlugins` lists. A different package
  variant can have the same display name and a different output path.
- Dependencies and tools accumulate. Put the full trigger list and Lua setup
  in one place. Conflicting settings fail. Omitting `lazy` leaves it unspecified
  until merging finishes. Different explicit booleans conflict.
- For a cycle, keep the Nix value finite with package back-references. Divine
  prepares every member's runtime before running the cycle's callbacks.
- Use `packages = [ pkgs.vimPlugins.nvim-cmp pkgs.vimPlugins.cmp-buffer ];`
  in place of `plugin` for one shared configuration in that order. Only
  derivations belong in this nonempty list. Put the full group in
  `dependPlugins` to request its setup. A reference to one member selects only
  its singleton configuration. Overlapping groups share physical loads and
  retain their own callbacks.
- Define each check name once across all occurrences. A single plugin can use
  `test` for a package-derived name or `tests.<name>` for explicit names. Groups
  require explicit names. Never set both fields on one definition.

## Diagnose the first failure

- **Loaded too soon** — inspect startup dependents in the graph and search
  common startup Lua for early commands or imports. Check every dependency's
  own timing. All plugins remain in `opt` regardless of startup demand.
- **Missing module or executable** — verify the actual Lua import and explicit
  plugin edge. For tools check `vim.fn.executable` inside the generated editor.
- **Missing setup effect** — verify the plugin's pinned Lua API. Prerequisites
  load first, followed by runtime preparation, `preConfig`, plugin scripts,
  opted-in after scripts and `config`. A custom `load` is a Lua body receiving
  the opt directory `name` and replaces the ordinary load step.
- **Missing after script** — use `loadAfter = true;` if setup needs the
  package's `after/plugin` scripts synchronously, for example with cmp-buffer.
  This also handles late `after/ftdetect`. Keep `after/ftplugin` under native
  filetype handling. An explicit policy applies across shared package loads.
- **Unclear load order** — inspect `(divine.lib.compile configuration).plan`
  and the built bundle's `plan.lua`. Fix the earliest runtime error and retry
  in a fresh process. A failed unit retains the error and partial effects.
