/**
  Construct checks without adding any test inputs to the runtime bundle.

  # Type

  ```
  import ./checks.nix :: { lib :: AttrSet, resolveConfiguration :: CompilationConfiguration -> Graph, mkBundle :: AttrSet -> Derivation } -> AttrSet -> AttrsOf Derivation
  ```
*/
{
  lib,
  resolveConfiguration,
  mkBundle,
}:
{
  pkgs,
  configuration,
  bundle ? mkBundle { inherit pkgs configuration; },
  neovim ?
    let
      # Only the test launcher may terminate an editor on an init error.
      checkedInit = pkgs.writeText "divine-check-init.lua" ''
        local ok, err = pcall(function()
          dofile("${bundle}/init.lua")
          require("divine").assert_startup()
        end)
        if not ok then
          io.stderr:write(tostring(err), "\n")
          vim.cmd("cquit! 1")
        end
      '';
    in
    pkgs.writeShellScriptBin "nvim" ''
      exec ${pkgs.neovim-unwrapped}/bin/nvim -u ${checkedInit} "$@"
    '',
}:
let
  graph = resolveConfiguration configuration;
  context = { inherit pkgs bundle neovim; };
in
lib.mapAttrs (
  name: test:
  let
    # Use callPackage-style argument selection, without callPackage's override
    # machinery. { pkgs }: works; omitted optional arguments retain defaults.
    args = builtins.intersectAttrs (builtins.functionArgs test.run) context;
    result = test.run args;
  in
  if lib.isDerivation result then
    result
  else
    throw "divine checks: test '${name}' at ${test.origin} must return a derivation"
) graph.tests
