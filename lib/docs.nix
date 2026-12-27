/**
  Generate documentation independently of runtime files and check derivations.

  # Type

  ```
  import ./docs.nix :: { lib :: AttrSet, resolveConfiguration :: CompilationConfiguration -> Graph } -> { pkgs :: PackageSet, configuration :: CompilationConfiguration } -> Derivation
  ```
*/
{ lib, resolveConfiguration }:
{ pkgs, configuration }:
let
  graph = resolveConfiguration configuration;
  documented = lib.filterAttrs (_: node: node.settings ? doc) graph.nodes;
  sections =
    lib.mapAttrsToList (
      id: node:
      lib.concatStringsSep "\n\n" [
        "## ${lib.getName node.package}"
        "Package: `${id}`"
        ("Declarations: " + lib.concatMapStringsSep ", " (origin: "`${origin}`") node.origins)
        node.settings.doc
      ]
    ) documented
    ++ lib.mapAttrsToList (
      id: node:
      lib.concatStringsSep "\n\n" [
        "## ${id}"
        ("Packages (load order): " + lib.concatMapStringsSep ", " (member: "`${member}`") node.members)
        ("Declarations: " + lib.concatMapStringsSep ", " (origin: "`${origin}`") node.origins)
        node.settings.doc
      ]
    ) (lib.filterAttrs (_: node: node.settings ? doc) graph.configurationNodes);
in
pkgs.writeText "divine-configuration.md" (
  lib.concatStringsSep "\n\n" ([ "# Configuration" ] ++ sections) + "\n"
)
