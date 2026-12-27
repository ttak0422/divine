/**
  Condense mutually reachable configuration vertices into prerequisite-first units.

  Physical membership never creates a dependency edge or a startup request.
  The caller decides which vertices request startup before propagation.

  # Type

  ```
  import ./units.nix :: { lib :: AttrSet, fail :: String -> a } -> AttrsOf Vertex -> [Unit]
  ```
*/
{ lib, fail }:
vertices:
let
  inherit (builtins)
    attrNames
    attrValues
    hasAttr
    mapAttrs
    ;
  /**
    Index every reachable ID, including the starting vertices, once.

    # Type

    ```
    closure :: (AttrsOf { dependencies :: [String], ... }) -> [String] -> AttrsOf Bool
    ```
  */
  closure =
    graph: starts:
    let
      entries = builtins.genericClosure {
        startSet = map (key: { inherit key; }) starts;
        operator = item: map (key: { inherit key; }) graph.${item.key}.dependencies;
      };
    in
    lib.genAttrs (map (entry: entry.key) entries) (_: true);

  # Keep the prototype's O(V²) worst-case reachability storage (ADR 0003).
  # Every vertex reaches itself. The first mutually reachable ID in lexical
  # order is the same representative for every vertex in its component.
  reachable = mapAttrs (id: _: closure vertices [ id ]) vertices;
  owner = mapAttrs (
    id: candidates: lib.findFirst (other: hasAttr id reachable.${other}) id (attrNames candidates)
  ) reachable;
  components = builtins.groupBy (id: owner.${id}) (attrNames vertices);

  units = mapAttrs (
    id: configurations:
    let
      prerequisites = lib.concatMap (member: vertices.${member}.dependencies) configurations;
      external = builtins.removeAttrs (builtins.groupBy (target: owner.${target}) prerequisites) [ id ];
    in
    {
      inherit id configurations;
      members = lib.unique (lib.concatMap (member: vertices.${member}.members) configurations);
      dependencies = attrNames external;
      cyclic = builtins.length configurations > 1 || builtins.elem id prerequisites;
    }
  ) components;
  ordered = lib.toposort (a: b: builtins.elem a.id b.dependencies) (attrValues units);
  seeds = lib.filterAttrs (
    _: members: lib.any (member: vertices.${member}.startup) members
  ) components;
  startup = closure units (attrNames seeds);
in
if ordered ? result then
  map (unit: unit // { startup = hasAttr unit.id startup; }) ordered.result
else
  fail "internal error: SCC condensation is cyclic"
