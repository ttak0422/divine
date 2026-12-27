/**
  Normalize known trigger forms for Nix comparison and runtime-plan compilation.

  Callers handle omission and supply the equality policy for string conditions.
  Deduplicate after event canonicalization. Preserve repeated key declarations
  so the runtime can check them for conflicts.

  # Type

  ```
  import ./trigger-forms.nix :: { lib :: AttrSet, fail :: String -> a, deduplicate? :: [String] -> [String] } -> AttrsOf (a -> [String | Key])
  ```
*/
{
  lib,
  fail,
  deduplicate ? lib.unique,
}:
let
  /**
    Validate and wrap one nonempty condition or list, preserving order and context.

    The first argument is the diagnostic context. An empty list is valid;
    empty strings and non-string list elements throw.

    # Type

    ```
    conditions :: String -> (String | [String]) -> [String]
    ```
  */
  conditions =
    context: value:
    let
      values = if builtins.isString value then [ value ] else value;
    in
    if builtins.isList values && lib.all (v: builtins.isString v && v != "") values then
      values
    else
      fail "${context} must be a string or a list of nonempty strings";

  parseKey = import ./trigger-key.nix;

  /**
    Normalize a key or list of keys, preserving declaration order.

    # Type

    ```
    keys :: (KeyInput | [KeyInput]) -> [Key]
    ```
  */
  keys =
    value:
    let
      entries = if builtins.isString value || builtins.isAttrs value then [ value ] else value;
    in
    if !builtins.isList entries then
      fail "onKeys must be a key or a list of keys"
    else
      map (
        entry:
        let
          key = parseKey entry;
        in
        if key == null then
          fail "onKeys entries need lhs and an optional single mode (n/i/x/s/t/o)"
        else
          key
      ) entries;
  eventNames = import ./events.nix;
  eventLookup = builtins.listToAttrs (
    map (name: {
      name = lib.toLower name;
      value = name;
    }) eventNames.names
    ++ lib.mapAttrsToList (name: value: {
      name = lib.toLower name;
      inherit value;
    }) eventNames.aliases
  );

  /**
    Canonicalize event spellings while preserving order, duplicates and context.

    # Type

    ```
    events :: (String | [String]) -> [String]
    ```
  */
  events =
    value:
    map (
      name:
      let
        lookupName = builtins.unsafeDiscardStringContext (lib.toLower name);
        canonical = eventLookup.${lookupName} or (fail "unknown onEvents event '${name}' (Neovim 0.12.4)");
      in
      builtins.appendContext canonical (builtins.getContext name)
    ) (conditions "onEvents" value);
  stringForms = {
    onEvents = events;
    onCommands = conditions "onCommands";
    onFiletypes = conditions "onFiletypes";
    onModules = conditions "onModules";
  };
in
lib.mapAttrs (
  _: normalize: value:
  deduplicate (normalize value)
) stringForms
// {
  onKeys = keys;
}
