/**
  Project a resolved graph into JSON-safe display data and Graphviz source.

  Never serialize arbitrary settings, Lua callbacks, checks or package metadata.
  Configuration membership is separate from dependency edges and SCC ownership.

  # Type

  ```
  import ./data.nix :: { lib :: AttrSet } -> Graph -> { data :: GraphView, dot :: String }
  ```
*/
{ lib }:
graph:
let
  vertices = graph.nodes // graph.configurationNodes;
  ids = builtins.attrNames vertices;
  indices = builtins.listToAttrs (
    lib.imap0 (index: id: {
      name = id;
      value = toString index;
    }) ids
  );
  /**
    Assign an internal SVG identifier, independent of display labels.

    # Type

    ```
    svgId :: String -> String
    ```
  */
  svgId = id: "graph-node-${indices.${id}}";
  owners = builtins.listToAttrs (
    lib.concatMap (
      unit:
      map (id: {
        name = id;
        value = unit;
      }) unit.configurations
    ) graph.units
  );
  # A package can be needed by a startup group even if its own unit is deferred.
  startupMembers = lib.genAttrs (lib.concatMap (
    unit: lib.optionals unit.startup unit.members
  ) graph.units) (_: true);
  # These are labels, not identities. Do not coerce a package to a string or
  # retain a name's string context; the export must not depend on the tool.
  toolNames =
    packages:
    lib.unique (
      map (
        package:
        let
          name = package.pname or package.name or null;
        in
        if builtins.isString name && name != "" then
          builtins.unsafeDiscardStringContext name
        else
          "(unnamed package)"
      ) packages
    );
  nodes = map (
    id:
    let
      node = vertices.${id};
      isPackage = builtins.hasAttr id graph.nodes;
      name = lib.getName node.package;
      unit = owners.${id};
    in
    {
      inherit id;
      svgId = svgId id;
      label =
        if !isPackage then
          "Packages: ${builtins.head node.origins}"
        else if name == "" then
          "(unnamed package)"
        else
          name;
      kind = if isPackage then "package" else "configuration";
      doc = node.settings.doc or null;
      inherit (node) origins dependencies;
      extraPackageNames = toolNames node.extraPackages;
      members = if isPackage then [ id ] else node.members;
      root = builtins.elem id graph.roots;
      unitId = unit.id;
      unitStartup = unit.startup;
      inherit (unit) cyclic;
      physicalStartup = if isPackage then startupMembers.${id} or false else null;
    }
  ) ids;
  data = {
    inherit nodes;
    inherit (graph) roots units;
    rootExtraPackageNames = toolNames (graph.rootExtraPackages or [ ]);
  };

  /**
    Quote one compact DOT label, preserving literal backslashes and quotes.

    Normalize control whitespace for display: JSON tab escapes are not DOT tab
    escapes. The data and inspector retain the original label unchanged.

    # Type

    ```
    quote :: String -> String
    ```
  */
  quote = value: builtins.toJSON (builtins.replaceStrings [ "\t" "\n" "\r" ] [ " " " " " " ] value);

  /**
    Return an internal DOT identifier unrelated to user-controlled names.

    # Type

    ```
    vertex :: String -> String
    ```
  */
  vertex = id: "n${indices.${id}}";
  nodeLines = map (
    node:
    "${vertex node.id} [id=${quote node.svgId}, label=${quote node.label}, "
    + "class=${quote (node.kind + lib.optionalString node.root " root")}];"
  ) nodes;
  clusters = lib.imap0 (
    index: unit:
    let
      count = builtins.length unit.configurations;
      label = "Cycle · ${toString count} node${lib.optionalString (count != 1) "s"}";
    in
    lib.optionalString unit.cyclic (
      "subgraph cluster_${toString index} {\n"
      + "label=${quote label}; labeljust=l; margin=18; style=\"rounded,dashed\";\n"
      + lib.concatMapStringsSep "\n" (id: "${vertex id};") unit.configurations
      + "\n}"
    )
  ) graph.units;
  /**
    Tag each link with both endpoints so the viewer can highlight incident
    edges without parsing Graphviz's titles or matching display names.

    # Type

    ```
    edge :: GraphViewNode -> String -> String -> String
    ```
  */
  edge =
    node: target: attributes:
    "${vertex node.id} -> ${vertex target} [class=\"${node.svgId} ${svgId target}\"${attributes}];";
  dependencies = lib.concatMap (
    node: map (dependency: edge node dependency "") (lib.unique node.dependencies)
  ) nodes;
  memberships = lib.concatMap (
    node:
    if node.kind == "package" then
      [ ]
    else
      lib.imap0 (
        index: member:
        edge node member
          ", style=dashed, arrowhead=none, constraint=false, label=${quote (toString (index + 1))}"
      ) node.members
  ) nodes;
in
{
  inherit data;
  dot = lib.concatStringsSep "\n" (
    [
      "digraph divine {"
      # Avoid a single tall column of unrelated plugins.
      "graph [pack=32, packmode=array];"
      "graph [rankdir=LR, bgcolor=transparent, pad=0.14, nodesep=0.55, ranksep=0.88, fontname=Helvetica, fontsize=11];"
      # Leave room for the icon and timing line. Plain labels remain readable without JavaScript.
      "node [shape=box, style=\"rounded,filled\", fillcolor=white, fontname=\"Helvetica-Bold\", fontsize=12, width=2.1, height=0.84, margin=\"0.5,0.12\"];"
      "edge [arrowsize=0.7, fontname=Helvetica, fontsize=10];"
    ]
    ++ nodeLines
    ++ clusters
    ++ dependencies
    ++ memberships
    ++ [ "}" ]
  );
}
