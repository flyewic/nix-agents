# Build-time skill generation and package skill collection helpers (zero IFD).
{ lib, validateName }:
let
  # Generate a skill directory containing `SKILL.md` from a CLI command (e.g. `tool --skill`).
  # Prepends YAML frontmatter only when `description` is set and stdout does not already start with `---`.
  mkCommandSkill =
    pkgs:
    {
      name,
      description ? null,
      package ? null,
      args ? [ "--skill" ],
      command ? null,
    }:
    let
      validName = validateName "skill" name;
      cmdStr =
        if command != null then
          command
        else if package != null then
          "${lib.escapeShellArg (lib.getExe package)} ${lib.escapeShellArgs args}"
        else
          throw "nix-agents: commandSkill '${validName}' must set either 'package' or 'command'";
      frontmatter = lib.optionalString (description != null) ''
        ---
        name: ${validName}
        description: ${description}
        ---

      '';
    in
    pkgs.runCommand "nix-agents-skill-${validName}"
      {
        inherit frontmatter;
        passAsFile = [ "frontmatter" ];
      }
      ''
        mkdir -p "$out"
        tmp="$TMPDIR/skill-out.md"
        ${cmdStr} > "$tmp"
        if [ ! -s "$tmp" ]; then
          echo "nix-agents: command for skill '${validName}' produced empty output" >&2
          exit 1
        fi
        first_line="$(sed -n '/[^[:space:]]/{p;q;}' "$tmp")"
        if [ -s "$frontmatterPath" ] && [ "$first_line" != "---" ]; then
          cat "$frontmatterPath" "$tmp" > "$out/SKILL.md"
        else
          cp "$tmp" "$out/SKILL.md"
        fi
      '';

  # Collect skill directories from Nix packages at build time (zero IFD) and overlay explicit skills.
  # Recognizes standard layouts:
  #   - $pkg/share/skills/<pkg>/<skill>/SKILL.md  (nixpkgs `installAgentSkills`)
  #   - $pkg/share/skills/<skill>/SKILL.md
  #   - $pkg/share/<pkg>/skills/<skill>/SKILL.md
  collectSkillsDir =
    pkgs:
    {
      name ? "nix-agents-skills",
      packages ? [ ],
      skills ? { },
    }:
    let
      drvPkgs = builtins.filter lib.isDerivation packages;
      pkgPaths = lib.concatMapStringsSep "\n" (p: "${p}") drvPkgs;
      explicitLines = lib.concatStringsSep "\n" (
        lib.mapAttrsToList (
          skillName: src:
          let
            valid = validateName "skill" skillName;
          in
          "ln -sfn ${lib.escapeShellArg (toString src)} \"$out/\"${lib.escapeShellArg valid}"
        ) skills
      );
    in
    pkgs.runCommand name
      {
        pkgList = pkgPaths;
        passAsFile = [ "pkgList" ];
      }
      ''
        mkdir -p "$out"
        shopt -s nullglob
        if [ -s "$pkgListPath" ]; then
          while IFS= read -r pkg || [ -n "$pkg" ]; do
            [ -n "$pkg" ] || continue
            for f in \
              "$pkg"/share/skills/*/*/SKILL.md \
              "$pkg"/share/skills/*/SKILL.md \
              "$pkg"/share/*/skills/*/SKILL.md
            do
              dir="$(dirname "$f")"
              skill="$(basename "$dir")"
              ln -sfn "$dir" "$out/$skill"
            done
          done < "$pkgListPath"
        fi
        ${explicitLines}
      '';
in
{
  inherit mkCommandSkill collectSkillsDir;
}
