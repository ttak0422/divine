{ pkgs }:
let
  api = import ../lib { inherit (pkgs) lib; };
  python = pkgs.python3.withPackages (ps: [ ps.pynvim ]);
  configuration.plugins = [
    {
      plugin = pkgs.runCommand "divine-startup-fixture" { } ''mkdir -p "$out/plugin"'';
      config = # lua
        ''
          vim.g.divine_started = true
          if vim.env.DIVINE_TEST_FAIL == "1" then error("fixture failed to open stdout") end
          vim.g.divine_finished = true
        '';
      tests.startup =
        { neovim, bundle }:
        pkgs.runCommand "divine-startup-check"
          {
            nativeBuildInputs = [
              pkgs.neovim-unwrapped
              pkgs.coreutils
              python
            ];
          }
          ''
            export HOME="$TMPDIR/home"
            export XDG_CONFIG_HOME="$HOME/config" XDG_DATA_HOME="$HOME/data"
            export XDG_STATE_HOME="$HOME/state" XDG_CACHE_HOME="$HOME/cache"
            export NVIM_LOG_FILE="$TMPDIR/nvim.log"
            mkdir -p "$HOME"
            timeout 60s python ${./startup-check.py} ${bundle}/init.lua ${neovim}/bin/nvim
            touch "$out"
          '';
    }
    {
      plugin = pkgs.runCommand "divine-lazy-fixture" { } ''mkdir -p "$out/plugin"'';
      lazy = true;
      onCommands = "DivineDeferredFixture";
      config = # lua
        ''error("lazy fixture ran at startup")'';
    }
  ];
in
(api.mkChecks { inherit pkgs configuration; }).startup
