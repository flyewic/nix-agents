# Pure-Nix serializers for harness configuration files (JSON, TOML, YAML).
{ lib }:
let
  # Quote a TOML key whenever it is not a bare key (`[A-Za-z0-9_-]+`).
  tomlKey = k: if builtins.match "^[A-Za-z0-9_-]+$" k != null then k else builtins.toJSON k;

  # Strip `null` values recursively before TOML encoding (TOML has no null type).
  stripNulls =
    v:
    if builtins.isAttrs v then
      lib.mapAttrs (_: stripNulls) (lib.filterAttrs (_: val: val != null) v)
    else if builtins.isList v then
      map stripNulls (builtins.filter (val: val != null) v)
    else
      v;

  toTomlValue =
    v:
    if builtins.isString v then
      builtins.toJSON v
    else if builtins.isBool v then
      if v then "true" else "false"
    else if builtins.isInt v || builtins.isFloat v then
      builtins.toJSON v
    else if builtins.isList v then
      "[${lib.concatMapStringsSep ", " toTomlValue v}]"
    else if builtins.isAttrs v then
      let
        clean = stripNulls v;
      in
      "{ ${
        lib.concatStringsSep ", " (lib.mapAttrsToList (k: val: "${tomlKey k} = ${toTomlValue val}") clean)
      } }"
    else
      throw "nix-agents: unsupported TOML value type (${builtins.typeOf v})";

  toTomlSection =
    prefix: rawAttrs:
    let
      attrs = stripNulls rawAttrs;
      scalars = lib.filterAttrs (_: v: !(builtins.isAttrs v)) attrs;
      tables = lib.filterAttrs (_: v: builtins.isAttrs v) attrs;
      scalarLines = lib.concatStringsSep "\n" (
        lib.mapAttrsToList (k: v: "${tomlKey k} = ${toTomlValue v}") scalars
      );
      body =
        if prefix != "" && scalars == { } && tables == { } then
          "[${prefix}]"
        else if scalars == { } then
          ""
        else if prefix != "" then
          "[${prefix}]\n${scalarLines}"
        else
          scalarLines;
      subTables = lib.concatStringsSep "\n\n" (
        lib.filter (s: s != "") (
          lib.mapAttrsToList (
            k: v:
            let
              key = tomlKey k;
              nextPrefix = if prefix == "" then key else "${prefix}.${key}";
            in
            toTomlSection nextPrefix v
          ) tables
        )
      );
    in
    lib.concatStringsSep "\n\n" (
      lib.filter (s: s != "") [
        body
        subTables
      ]
    );

  toToml =
    attrs:
    let
      rendered = toTomlSection "" attrs;
    in
    if rendered == "" then "" else rendered + "\n";

  toJson = v: builtins.toJSON v + "\n";

  # YAML 1.1/1.2 reserved words that parsers interpret as non-string scalars when unquoted.
  yamlReserved = {
    yes = true;
    no = true;
    on = true;
    off = true;
    "true" = true;
    "false" = true;
    "null" = true;
    "~" = true;
  };

  # Pure-Nix YAML serializer (for harnesses like oh-my-pi whose config is YAML).
  # Strings are JSON-quoted so reserved words, colons, and multiline strings round-trip safely.
  yamlKey =
    k:
    if
      builtins.match "^[A-Za-z0-9_-]+$" k != null
      && !(yamlReserved ? ${lib.toLower k})
      && builtins.match "^-?[0-9].*$" k == null
    then
      k
    else
      builtins.toJSON k;

  toYamlLines =
    indent: v:
    let
      pad = lib.concatStrings (builtins.genList (_: "  ") indent);
    in
    if v == null then
      "null"
    else if builtins.isBool v then
      if v then "true" else "false"
    else if builtins.isInt v || builtins.isFloat v || builtins.isString v then
      builtins.toJSON v
    else if builtins.isList v then
      if v == [ ] then
        "[]"
      else
        lib.concatStringsSep "\n" (
          map (
            item:
            if (builtins.isAttrs item && item != { }) || (builtins.isList item && item != [ ]) then
              "${pad}-\n${toYamlLines (indent + 1) item}"
            else
              "${pad}- ${toYamlLines 0 item}"
          ) v
        )
    else if builtins.isAttrs v then
      if v == { } then
        "{}"
      else
        lib.concatStringsSep "\n" (
          lib.mapAttrsToList (
            k: val:
            let
              key = yamlKey k;
            in
            if (builtins.isAttrs val && val != { }) || (builtins.isList val && val != [ ]) then
              "${pad}${key}:\n${toYamlLines (indent + 1) val}"
            else
              "${pad}${key}: ${toYamlLines 0 val}"
          ) v
        )
    else
      throw "nix-agents: unsupported YAML value type (${builtins.typeOf v})";

  toYaml = v: (toYamlLines 0 v) + "\n";
in
{
  inherit toToml toJson toYaml;
}
