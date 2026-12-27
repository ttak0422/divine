/**
  Return a canonical key or null for an invalid declaration.

  The option schema checks the shape without replacing the supplied value.
  Trigger normalization uses the same parser and reports its own diagnostic.

  # Type

  ```
  import ./trigger-key.nix :: a -> Key | Null
  ```
*/
entry:
let
  key = if builtins.isString entry then { lhs = entry; } else entry;
  mode = key.mode or "n";
in
if
  builtins.isAttrs key
  && key ? lhs
  && builtins.isString key.lhs
  && key.lhs != ""
  &&
    builtins.attrNames (
      builtins.removeAttrs key [
        "lhs"
        "mode"
      ]
    ) == [ ]
  && builtins.elem mode [
    "n"
    "i"
    "x"
    "s"
    "o"
    "t"
  ]
then
  {
    inherit (key) lhs;
    inherit mode;
  }
else
  null
