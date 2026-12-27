{ lib }:
let
  /**
    Inspect one finite package/definition tree without assigning defaults.

    Named types are documented in ../docs/nix-types.md.

    # Type

    ```
    inspect :: (Package | Definition) -> InspectedDefinition
    ```
  */
  inspect =
    entry:
    let
      definition = if lib.isDerivation entry then { plugin = entry; } else entry;
      dependencies = definition.dependPlugins or [ ];
    in
    if
      !builtins.isAttrs definition
      || (definition ? plugin) == (definition ? packages)
      || (definition ? plugin && !lib.isDerivation definition.plugin)
      || (
        definition ? packages
        && (
          !builtins.isList definition.packages
          || definition.packages == [ ]
          || !lib.all lib.isDerivation definition.packages
        )
      )
    then
      throw "divine prototype: expected a package or exactly one of plugin and nonempty packages"
    else if definition ? packages && definition ? test then
      throw "divine prototype: packages definitions require explicitly named tests"
    else if !builtins.isList dependencies then
      throw "divine prototype: dependency definitions must be a list"
    else if definition ? lazy && definition.lazy != null && !builtins.isBool definition.lazy then
      throw "divine prototype: an explicit load-timing flag must be boolean or null"
    else if definition ? test && definition ? tests then
      throw "divine prototype: a definition cannot contain both test and tests"
    else if definition ? test && !builtins.isFunction definition.test then
      throw "divine prototype: test must be a function returning a derivation; use tests.<name> for named checks"
    else if
      definition ? tests
      && (
        !builtins.isAttrs definition.tests
        || !lib.all builtins.isFunction (builtins.attrValues definition.tests)
      )
    then
      throw "divine prototype: tests must be an attribute set of functions"
    else
      {
        inherit definition;
        dependencies = map inspect dependencies;
      };
  inspectDefinitions =
    entries:
    if builtins.isList entries then
      map inspect entries
    else
      throw "divine prototype: expected a list of plugin definitions";
  resolve = import ./resolve.nix { inherit lib inspectDefinitions; };
  inherit (import ./options.nix { inherit lib; }) normalize;
  /**
    Apply the shared input normalization before a private resolver strategy.

    # Type

    ```
    withNormalizedInput :: (Configuration -> Graph) -> CompilationConfiguration -> Graph
    ```
  */
  withNormalizedInput = resolver: configuration: resolver (normalize configuration);
  resolveConfiguration = withNormalizedInput resolve;
  resolveGraph = import ./resolve.nix {
    inherit lib inspectDefinitions;
    graphOnly = true;
  };
  compile = import ./compile.nix { inherit lib resolveConfiguration; };
  mkBundle = import ./bundle.nix { inherit lib compile; };
in
{
  /**
    Inspect finite package/definition trees without assigning load defaults.

    # Type

    ```
    inspectDefinitions :: [Package | Definition] -> [InspectedDefinition]
    ```

    # Arguments

    entries
    : Provisional definitions; dependencies use the same recursive form.
  */
  inherit inspectDefinitions;

  /**
    Resolve finite declarations into an opt-only graph and dependency-first SCC units.

    All names and policies are provisional; see docs/resolution.md for review decisions.

    # Type

    ```
    resolve :: Configuration -> Graph
    ```
  */
  inherit resolve;

  /**
    Compile declarations with startup loading by default into a provisional Lua runtime plan.

    # Type

    ```
    compile :: CompilationConfiguration -> Compiled
    ```
  */
  inherit compile;

  /**
    Build an opt-only runtime tree with an init.lua entry point.

    # Type

    ```
    mkBundle :: { pkgs :: PackageSet, configuration :: CompilationConfiguration } -> Derivation
    ```
  */
  inherit mkBundle;

  /**
    Build named checks separately, evaluating each test function only on demand.

    # Type

    ```
    mkChecks :: { pkgs :: PackageSet, configuration :: CompilationConfiguration, bundle? :: Derivation, neovim? :: Derivation } -> AttrsOf Derivation
    ```
  */
  mkChecks = import ./checks.nix { inherit lib resolveConfiguration mkBundle; };

  /**
    Build a standalone Markdown document from inline documentation and origins.

    # Type

    ```
    mkDocs :: { pkgs :: PackageSet, configuration :: CompilationConfiguration } -> Derivation
    ```
  */
  mkDocs = import ./docs.nix { inherit lib resolveConfiguration; };

  /**
    Build an offline HTML dependency graph with inline documentation on hover.

    # Type

    ```
    mkGraph :: { pkgs :: PackageSet, configuration :: CompilationConfiguration } -> Derivation
    ```
  */
  mkGraph = import ./graph.nix {
    inherit lib;
    resolveConfiguration = withNormalizedInput resolveGraph;
  };
}
