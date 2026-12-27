/**
  A deferred plugin with an explicit prerequisite and a first-use check.

  # Type

  ```
  import ./configuration.nix :: { pkgs :: PackageSet } -> CompilationConfiguration
  ```
*/
{ pkgs }:
{
  plugins = [
    {
      plugin = pkgs.vimPlugins.telescope-nvim;
      lazy = true;
      onCommands = "Telescope";
      onModules = "telescope";
      dependPlugins = [
        {
          plugin = pkgs.vimPlugins.plenary-nvim;
          lazy = true;
        }
      ];
      extraPackages = [
        pkgs.ripgrep
        pkgs.fd
      ];
      config = # lua
        ''
          require("telescope").setup({ defaults = { prompt_prefix = "Find> " } })
        '';
      doc = "Run `:Telescope find_files` or require `telescope.builtin` to load Telescope.";

      tests.telescope-handoff =
        { pkgs, neovim }:
        let
          smoke =
            pkgs.writeText "telescope-handoff.lua" # lua
              ''
                assert(package.loaded.telescope == nil, "Telescope loaded during startup")
                local plenary = "lua/plenary/path.lua"
                assert(#vim.api.nvim_get_runtime_file(plenary, false) == 0, "Plenary loaded during startup")
                if arg[1] == "command" then
                  vim.cmd("Telescope find_files")
                  assert(vim.bo.filetype == "TelescopePrompt", "the first command did not open the picker")
                  require("telescope.actions").close(vim.api.nvim_get_current_buf())
                elseif arg[1] == "completion" then
                  local items = vim.fn.getcompletion("Telescope find_", "cmdline")
                  assert(vim.tbl_contains(items, "find_files"), "missing completion in " .. vim.inspect(items))
                else
                  assert(type(require("telescope.builtin").find_files) == "function")
                end
                assert(package.loaded.telescope, "first use did not load Telescope")
                assert(#vim.api.nvim_get_runtime_file(plenary, false) == 1, "missing Plenary runtime")
                assert(require("telescope.config").values.prompt_prefix == "Find> ", "setup did not run")
                assert(vim.fn.executable("rg") == 1 and vim.fn.executable("fd") == 1)
              '';
        in
        pkgs.runCommand "divine-telescope-handoff" { } ''
          export HOME="$TMPDIR/home"
          mkdir -p "$HOME"
          for first in command completion module; do
            ${neovim}/bin/nvim --headless -n -i NONE -l ${smoke} "$first"
          done
          touch "$out"
        '';
    }
  ];
}
