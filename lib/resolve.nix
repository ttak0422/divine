/**
  Construct the resolver from the Nixpkgs library and definition inspector.

  Named types are documented in ../docs/nix-types.md. Unknown root fields and
  settings are retained; only explicit dependPlugins create graph edges.

  # Type

  ```
  import ./resolve.nix :: { lib :: AttrSet, inspectDefinitions :: [Package | Definition] -> [InspectedDefinition], graphOnly? :: Bool } -> Configuration -> Graph
  ```
*/
{
  lib,
  inspectDefinitions,
  graphOnly ? false,
}:
request@{
  plugins,
  extraPackages ? [ ],
  ...
}:
let
  inherit (builtins)
    attrNames
    deepSeq
    foldl'
    listToAttrs
    mapAttrs
    ;

  /**
    Raise a resolver diagnostic; this function never returns a value.

    # Type

    ```
    fail :: String -> a
    ```
  */
  fail = message: throw "divine resolver: ${message}";

  /**
    Return the context-free output-path identity of a package.

    # Type

    ```
    key :: Package -> String
    ```
  */
  # Accepted package-node identity, not configuration-unit identity: see ADR 0001.
  # IDs must be context-free; original package values retain their build dependencies.
  key = package: builtins.unsafeDiscardStringContext (toString package);

  mergeSettings = import ./resolve/settings.nix { inherit lib fail; };

  /**
    Validate a tool list; the runtime also deduplicates and sorts by output path.
    The graph-only resolver preserves declaration order and never compares paths.

    The first argument is the diagnostic context. Preserve the first package
    value for each identity, including its original derivation attributes.

    # Type

    ```
    packageSet :: String -> [Package] -> [Package]
    ```
  */
  packageSet =
    context: values:
    if !builtins.isList values || !lib.all lib.isDerivation values then
      fail "${context} must be a list of packages"
    else if graphOnly then
      values
    else
      # listToAttrs keeps the first value per path, attrValues follows path order.
      builtins.attrValues (listToAttrs (map (package: lib.nameValuePair (key package) package) values));

  /**
    Assign each occurrence its location and ID once. Parents and roots use
    these same IDs, including for nested package groups.

    # Type

    ```
    collect :: String -> InspectedDefinition -> { id :: String, occurrences :: [Occurrence] }
    ```
  */
  collect =
    origin: node:
    let
      inherit (node) definition;
      id = if definition ? packages then "packages:${origin}" else key definition.plugin;
      children = lib.imap0 (i: collect "${origin}.dependPlugins[${toString i}]") node.dependencies;
    in
    {
      inherit id;
      occurrences = [
        {
          inherit id origin definition;
          dependencies = map (child: child.id) children;
        }
      ]
      ++ lib.concatMap (child: child.occurrences) children;
    };
  trees = lib.imap0 (i: collect "plugins[${toString i}]") (inspectDefinitions plugins);
  occurrences = lib.concatMap (tree: tree.occurrences) trees;
  configurations = builtins.filter (o: o.definition ? packages) occurrences;

  # Keep explicit declarations first for package selection and provenance.
  # A member contributes only its physical loadAfter policy, never group hooks.
  packageOccurrences =
    builtins.filter (o: !(o.definition ? packages)) occurrences
    ++ lib.concatMap (
      o:
      lib.imap0 (i: package: {
        id = key package;
        origin = "${o.origin}.packages[${toString i}]";
        definition = {
          plugin = package;
        }
        // lib.optionalAttrs (o.definition ? loadAfter) {
          inherit (o.definition) loadAfter;
        };
        dependencies = [ ];
        memberOnly = true;
      }) o.definition.packages
    ) configurations;
  byPackage = builtins.groupBy (o: o.id) packageOccurrences;
  singletons = mapAttrs (_: builtins.filter (o: !(o.memberOnly or false))) byPackage;

  /**
    Collect named tests without comparing functions or evaluating their bodies.

    Names are global within one configuration. Repeated declarations, including
    the same function, fail with both input locations rather than being dropped.

    # Type

    ```
    tests :: AttrsOf { run :: CheckFunction, origin :: String }
    ```
  */
  tests = foldl' (
    acc: occurrence:
    let
      definition = occurrence.definition;
      declared =
        if definition ? test then
          {
            ${lib.getName definition.plugin} = definition.test;
          }
        else
          definition.tests or { };
    in
    if !builtins.isAttrs declared || !lib.all builtins.isFunction (builtins.attrValues declared) then
      fail "tests at ${occurrence.origin} must be an attribute set of functions"
    else
      foldl' (
        state: name:
        if name == "" then
          fail "test names at ${occurrence.origin} must be nonempty"
        else if builtins.hasAttr name state then
          fail "duplicate test '${name}' at ${state.${name}.origin} and ${occurrence.origin}; use tests.<explicit-name> with unique names"
        else
          state
          // {
            ${name} = {
              run = declared.${name};
              inherit (occurrence) origin;
            };
          }
      ) acc (attrNames declared)
  ) { } occurrences;

  nodes = mapAttrs (
    id: declarations:
    let
      settings = mergeSettings id singletons.${id};
      dependencies = lib.concatMap (o: o.dependencies) singletons.${id};
      afterSettings = lib.unique (
        lib.concatMap (o: lib.optional (o.definition ? loadAfter) o.definition.loadAfter) declarations
      );
    in
    {
      inherit id;
      settings =
        settings
        // lib.optionalAttrs (afterSettings != [ ]) {
          loadAfter =
            if builtins.length afterSettings == 1 then
              builtins.head afterSettings
            else
              fail "conflicting loadAfter policies for '${id}' across package units";
        };
      package = (builtins.head declarations).definition.plugin;
      placement = "opt";
      dependencies = attrNames (builtins.groupBy lib.id dependencies);
      extraPackages = packageSet "extraPackages for '${id}'" (
        lib.concatMap (o: o.definition.extraPackages or [ ]) singletons.${id}
      );
      origins = map (o: o.origin) declarations;
    }
  ) byPackage;
  configurationNodes = listToAttrs (
    map (o: {
      name = o.id;
      value = {
        inherit (o) id dependencies;

        # Duplicate packages are harmless: retain the first declaration position.
        members = lib.unique (map key o.definition.packages);
        settings = mergeSettings o.id [ o ];
        origins = [ o.origin ];
        extraPackages = packageSet "extraPackages for '${o.id}'" (o.definition.extraPackages or [ ]);
      };
    }) configurations
  );
  # Only configuration vertices participate in the dependency graph.
  # Membership alone must not seed a singleton load before group preConfig.
  vertices =
    mapAttrs (id: node: {
      inherit (node) dependencies;
      members = [ id ];
      startup = singletons.${id} != [ ] && !node.settings.lazy;
    }) nodes
    // mapAttrs (_: node: {
      inherit (node) dependencies members;
      startup = !node.settings.lazy;
    }) configurationNodes;
  units = import ./resolve/units.nix { inherit lib fail; } vertices;

  rootTools = packageSet "root extraPackages" extraPackages;
  tools = packageSet "extraPackages" (
    rootTools
    ++ lib.concatMap (node: node.extraPackages) (builtins.attrValues (nodes // configurationNodes))
  );

  /**
    Force tool validation without traversing opaque derivation attributes.
    The graph exporter can inspect names without resolving output paths.

    # Type

    ```
    validateTools :: [Package] -> Int | [String]
    ```
  */
  validateTools = packages: if graphOnly then builtins.length packages else map key packages;
  validation = [
    (attrNames tests)
    (mapAttrs (_: node: {
      fields = attrNames node.settings;
      inherit (node) dependencies;
      loadAfter = node.settings.loadAfter or false;
      tools = validateTools node.extraPackages;
    }) nodes)
    (validateTools tools)
  ];
in
deepSeq validation (
  {
    inherit
      nodes
      units
      tests
      configurationNodes
      ;
    roots = lib.unique (map (tree: tree.id) trees);
    startupUnits = map (unit: unit.id) (builtins.filter (unit: unit.startup) units);
    extraPackages = tools;
    metadata = builtins.removeAttrs request [
      "plugins"
      "extraPackages"
    ];
  }
  // lib.optionalAttrs graphOnly { rootExtraPackages = rootTools; }
)
