/**
  Merge declarations for one configuration and then default omitted timing.

  The first supplied value and its location stay together during comparison.
  Checking the field names forces conflicts without evaluating unique settings.

  # Type

  ```
  import ./settings.nix :: { lib :: AttrSet, fail :: String -> a } -> String -> [Occurrence] -> AttrSet
  ```
*/
{ lib, fail }:
let
  inherit (builtins) attrNames deepSeq foldl';

  /**
    Compare values recursively, including the build context of strings.

    Unequal Nix types return false. Evaluation or comparison can throw;
    mergeSettings catches failures and reports a conflicting setting.

    # Type

    ```
    sameValue :: a -> b -> Bool
    ```
  */
  sameValue =
    a: b:
    if builtins.typeOf a != builtins.typeOf b then
      false
    else if builtins.isString a then
      a == b && builtins.getContext a == builtins.getContext b
    else if builtins.isList a then
      builtins.length a == builtins.length b && lib.all lib.id (lib.zipListsWith sameValue a b)
    else if builtins.isAttrs a then
      if lib.isDerivation a && lib.isDerivation b then
        sameValue (toString a) (toString b)
      else
        attrNames a == attrNames b && lib.all (name: sameValue a.${name} b.${name}) (attrNames a)
    else
      a == b;
  triggerForms = import ../trigger-forms.nix { inherit lib fail; };

  /**
    Normalize valid trigger representations for comparison only.

    Preserve the first supplied settings and omission. Invalid raw resolver
    metadata falls back to strict equality; compiler validation remains separate.
    Conditions deduplicate with context-sensitive equality, never by sorting or
    combining declarations. Key duplicates remain observable runtime conflicts.

    # Type

    ```
    comparisonValue :: String -> a -> a
    ```
  */
  comparisonValue =
    field: value:
    if !builtins.hasAttr field triggerForms then
      value
    else
      let
        comparison = builtins.tryEval (
          let
            entries = triggerForms.${field} value;
            normalized =
              if field == "onKeys" then
                entries
              else
                foldl' (acc: entry: if lib.any (sameValue entry) acc then acc else acc ++ [ entry ]) [ ] entries;
          in
          deepSeq normalized normalized
        );
      in
      if comparison.success then comparison.value else value;

  /**
    Extract only supplied settings. Null is unspecified for timing alone.

    # Type

    ```
    settingsOf :: Definition -> AttrSet
    ```
  */
  settingsOf =
    definition:
    lib.filterAttrs (name: value: name != "lazy" || value != null) (
      builtins.removeAttrs definition [
        "plugin"
        "packages"
        "dependPlugins"
        "extraPackages"
        "test"
        "tests"
      ]
    );
in
id: declarations:
let
  fields = foldl' (
    acc: occurrence:
    let
      supplied = settingsOf occurrence.definition;
    in
    foldl' (
      state: field:
      let
        value = supplied.${field};
        previous = state.${field};
        comparison = comparisonValue field value;
        equal = builtins.tryEval (sameValue previous.comparison comparison);
      in
      if !(builtins.hasAttr field state) then
        state
        // {
          ${field} = {
            inherit value comparison;
            inherit (occurrence) origin;
          };
        }
      else if equal.success && equal.value then
        state
      else
        fail "conflicting field '${field}' for '${id}' at ${previous.origin} and ${occurrence.origin}"
    ) acc (attrNames supplied)
  ) { } declarations;
in
{ lazy = false; } // builtins.mapAttrs (_: entry: entry.value) fields
