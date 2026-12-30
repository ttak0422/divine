{
  description = "Neovim configuration with divine";

  inputs.divine.url = "github:ttak0422/divine";
  inputs.nixpkgs.follows = "divine/nixpkgs";

  /**
    Build a bundle, documentation, a graph and isolated plugin checks.

    # Type

    ```
    outputs :: { divine :: AttrSet, nixpkgs :: AttrSet, ... } -> AttrSet
    ```
  */
  outputs =
    { divine, nixpkgs, ... }:
    let
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
      perSystem = nixpkgs.lib.genAttrs systems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          configuration = import ./configuration.nix { inherit pkgs; };
          bundle = divine.lib.mkBundle { inherit pkgs configuration; };
        in
        {
          packages = {
            default = bundle;
            documentation = divine.lib.mkDocs { inherit pkgs configuration; };
            graph = divine.lib.mkGraph { inherit pkgs configuration; };
          };
          checks = divine.lib.mkChecks { inherit pkgs configuration bundle; };
        }
      );
    in
    {
      packages = builtins.mapAttrs (_: result: result.packages) perSystem;
      checks = builtins.mapAttrs (_: result: result.checks) perSystem;
    };
}
