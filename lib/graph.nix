/**
  Build a standalone offline HTML dependency graph from configuration docs.

  Graphviz is a build-time tool only. The output does not change the runtime
  bundle, force the runtime plan or evaluate check functions. Documentation is
  parsed at build time and rendered with safe DOM elements.

  # Type

  ```
  import ./graph.nix :: { lib :: AttrSet, resolveConfiguration :: CompilationConfiguration -> Graph } -> { pkgs :: PackageSet, configuration :: CompilationConfiguration } -> Derivation
  ```
*/
{ lib, resolveConfiguration }:
{ pkgs, configuration }:
let
  graph = resolveConfiguration configuration;
  view = import ./graph/data.nix { inherit lib; } graph;

  data = pkgs.writeText "divine-graph.json" (builtins.toJSON view.data);
  python = pkgs.python3.withPackages (ps: [ ps.markdown-it-py ]);
  template =
    builtins.replaceStrings
      [ "@@GRAPH_STYLE@@" "@@GRAPH_SCRIPT@@" ]
      [
        (builtins.readFile ./graph/viewer.css)
        (builtins.readFile ./graph/viewer.js)
      ]
      (builtins.readFile ./graph/viewer.html);
  parts = lib.splitString "@@GRAPH_SVG@@" template;
  prefix = pkgs.writeText "divine-graph-prefix.html" (builtins.head parts);
  suffix = pkgs.writeText "divine-graph-suffix.html" (builtins.elemAt parts 1);
  dot = pkgs.writeText "divine-graph.dot" view.dot;
in
assert builtins.length parts == 2;
pkgs.runCommand "divine-graph.html" { nativeBuildInputs = [ pkgs.graphviz ]; } ''
  dot -Tsvg ${dot} > graph.svg
  cat ${prefix} > "$out"
  sed -n '/<svg/,$p' graph.svg >> "$out"
  ${python}/bin/python ${./graph/markdown.py} ${data} ${suffix} >> "$out"
''
