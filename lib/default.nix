{ lib }:
let
  harnesses = import ./harnesses.nix { inherit lib; };

  builtinSkills = {
    nix-agents = ../skills/nix-agents;
  };

  # Validate a safe single path segment (no empty string, slashes, or dot-segments).
  validateName =
    kind: name:
    if name == "" || name == "." || name == ".." || lib.hasInfix "/" name || lib.hasInfix "\\" name then
      throw "nix-agents: invalid ${kind} name '${name}' (must be a non-empty single path segment)"
    else
      name;

  # Normalize CRLF to LF and trim trailing newlines.
  normalizeRuleText =
    raw:
    let
      lf = builtins.replaceStrings [ "\r\n" ] [ "\n" ] raw;
      trim =
        s:
        let
          len = builtins.stringLength s;
        in
        if len > 0 && builtins.substring (len - 1) 1 s == "\n" then
          trim (builtins.substring 0 (len - 1) s)
        else
          s;
    in
    trim lf;

  # Resolve a rule entry (path, store-path string, derivation, string, or { path | text }).
  readRule =
    entry:
    if builtins.isPath entry || lib.isDerivation entry then
      builtins.readFile entry
    else if builtins.isString entry then
      if lib.isStorePath entry then builtins.readFile entry else entry
    else if builtins.isAttrs entry && entry ? path then
      builtins.readFile entry.path
    else if builtins.isAttrs entry && entry ? text then
      entry.text
    else
      throw "nix-agents: rule entry must be a path, derivation, string, or { path | text } attrset";

  # Render a list of rules into one markdown document.
  renderRules =
    rules:
    let
      parts = builtins.filter (s: s != "") (map (r: normalizeRuleText (readRule r)) rules);
    in
    if parts == [ ] then "" else (lib.concatStringsSep "\n\n" parts) + "\n";

  # Convert a command entry (path, store-path string, derivation, or markdown string) into a file spec.
  commandSpec =
    entry:
    if builtins.isPath entry || lib.isDerivation entry then
      { source = entry; }
    else if builtins.isString entry then
      if lib.isStorePath entry then { source = entry; } else { text = entry; }
    else
      throw "nix-agents: command entry must be a path, derivation, or string";

  # Normalize command attrset keys to `<base>.md` before merging so `foo` and `foo.md` never collide silently.
  normalizeCommands =
    cmds:
    lib.mapAttrs' (
      rawName: entry:
      let
        name = validateName "command" rawName;
        fileName = if lib.hasSuffix ".md" name then name else "${name}.md";
      in
      lib.nameValuePair fileName entry
    ) cmds;

  # Deep-merge extra MCP server overrides onto global MCP servers, ignoring null/empty defaults
  # in the override when the base server already defines a field.
  mergeMcpServers =
    base: extra:
    let
      cleanOverride =
        srv:
        lib.filterAttrs (
          k: v:
          v != null
          && !(k == "args" && v == [ ])
          && !(k == "env" && v == { })
          && !(k == "headers" && v == { })
        ) srv;
    in
    base
    // (lib.mapAttrs (
      name: srv: if base ? ${name} then base.${name} // (cleanOverride srv) else srv
    ) extra);

  # Insert a file spec into either `homeFiles` or `xdgConfigFiles`.
  placeFile =
    scope: path: spec:
    if scope == "home" then
      {
        homeFiles.${path} = spec;
        xdgConfigFiles = { };
      }
    else if scope == "xdgConfig" then
      {
        homeFiles = { };
        xdgConfigFiles.${path} = spec;
      }
    else
      throw "nix-agents: unknown file scope '${scope}'";

  # Merge a list of `{ homeFiles; xdgConfigFiles; }` fragments.
  mergePlans =
    plans:
    lib.foldl'
      (acc: p: {
        homeFiles = acc.homeFiles // (p.homeFiles or { });
        xdgConfigFiles = acc.xdgConfigFiles // (p.xdgConfigFiles or { });
      })
      {
        homeFiles = { };
        xdgConfigFiles = { };
      }
      plans;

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
          while IFS= read -r pkg; do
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

  # Build the complete `{ homeFiles; xdgConfigFiles; }` projection for all enabled harnesses.
  mkPlan =
    {
      pkgs ? null,
      rules ? [ ],
      skills ? { },
      skillPackages ? [ ],
      commands ? { },
      mcpServers ? { },
      sharedSkills ? true,
      harnessConfigs ? { },
    }:
    let
      validatedSkills = lib.mapAttrs' (k: v: lib.nameValuePair (validateName "skill" k) v) skills;
      hasGlobalSkillPkgs = pkgs != null && skillPackages != [ ];

      enabledHarnesses = lib.filterAttrs (
        name: hcfg: (hcfg.enable or false) && (harnesses ? ${name})
      ) harnessConfigs;

      hasAnyHarness = enabledHarnesses != { };

      sharedMergedSkillsDir =
        if hasGlobalSkillPkgs then
          collectSkillsDir pkgs {
            name = "nix-agents-skills";
            packages = skillPackages;
            skills = validatedSkills;
          }
        else
          null;

      # Shared cross-harness skills at ~/.agents/skills (merged dir when skillPackages is used,
      # otherwise individual ~/.agents/skills/<name> symlinks).
      sharedSkillsPlan =
        if !sharedSkills || !hasAnyHarness then
          {
            homeFiles = { };
            xdgConfigFiles = { };
          }
        else if sharedMergedSkillsDir != null then
          {
            homeFiles.".agents/skills" = {
              source = sharedMergedSkillsDir;
            };
            xdgConfigFiles = { };
          }
        else if validatedSkills != { } then
          {
            homeFiles = lib.mapAttrs' (
              skillName: src: lib.nameValuePair ".agents/skills/${skillName}" { source = src; }
            ) validatedSkills;
            xdgConfigFiles = { };
          }
        else
          {
            homeFiles = { };
            xdgConfigFiles = { };
          };

      # Project resources for one enabled harness.
      planForHarness =
        name: hcfg:
        let
          adapter = harnesses.${name};
          allRules = rules ++ (hcfg.extraRules or [ ]);
          extraValidatedSkills = lib.mapAttrs' (k: v: lib.nameValuePair (validateName "skill" k) v) (
            hcfg.extraSkills or { }
          );
          extraSkillPkgs = hcfg.extraSkillPackages or [ ];
          allSkills = validatedSkills // extraValidatedSkills;
          allSkillPkgs = skillPackages ++ extraSkillPkgs;
          useMergedSkills = pkgs != null && allSkillPkgs != [ ];
          harnessMergedSkillsDir =
            if !useMergedSkills then
              null
            else if extraValidatedSkills == { } && extraSkillPkgs == [ ] then
              sharedMergedSkillsDir
            else
              collectSkillsDir pkgs {
                name = "nix-agents-skills-${name}";
                packages = allSkillPkgs;
                skills = allSkills;
              };
          allCommands = (normalizeCommands commands) // (normalizeCommands (hcfg.extraCommands or { }));
          allMcp = mergeMcpServers mcpServers (hcfg.extraMcpServers or { });
          settings = hcfg.settings or { };
          mutableSettings = hcfg.mutableSettings or true;
          rawRulesText = renderRules allRules;
          rulesText =
            if rawRulesText == "" then
              ""
            else if adapter.rulesTarget != null && (adapter.rulesTarget ? transform) then
              adapter.rulesTarget.transform rawRulesText
            else
              rawRulesText;

          rulesPlan =
            if adapter.rulesTarget != null && rulesText != "" then
              placeFile adapter.rulesTarget.scope adapter.rulesTarget.path { text = rulesText; }
            else
              { };

          skillsPlan =
            if adapter.skillsDir == null then
              { }
            else if harnessMergedSkillsDir != null then
              placeFile adapter.skillsDir.scope adapter.skillsDir.path { source = harnessMergedSkillsDir; }
            else if allSkills != { } then
              mergePlans (
                lib.mapAttrsToList (
                  skillName: src:
                  placeFile adapter.skillsDir.scope "${adapter.skillsDir.path}/${skillName}" { source = src; }
                ) allSkills
              )
            else
              { };

          commandsPlan =
            if adapter.commandsDir != null && allCommands != { } then
              mergePlans (
                lib.mapAttrsToList (
                  fileName: entry:
                  placeFile adapter.commandsDir.scope "${adapter.commandsDir.path}/${fileName}" (commandSpec entry)
                ) allCommands
              )
            else
              { };

          settingsPlan =
            if adapter.settingsTarget != null then
              let
                merged =
                  if adapter.settingsTarget ? mergeMcp then
                    adapter.settingsTarget.mergeMcp settings allMcp
                  else
                    settings;
              in
              if merged != { } then
                placeFile adapter.settingsTarget.scope adapter.settingsTarget.path {
                  text = adapter.settingsTarget.format merged;
                  mutable = mutableSettings;
                }
              else
                { }
            else
              { };

          mcpPlan =
            if (adapter ? mcpTarget) && adapter.mcpTarget != null && allMcp != { } then
              placeFile adapter.mcpTarget.scope adapter.mcpTarget.path {
                text = adapter.mcpTarget.format (adapter.mcpTarget.wrap allMcp);
                mutable = mutableSettings;
              }
            else
              { };
        in
        mergePlans [
          rulesPlan
          skillsPlan
          commandsPlan
          settingsPlan
          mcpPlan
        ];

      perHarnessPlans = lib.mapAttrsToList planForHarness enabledHarnesses;
    in
    mergePlans ([ sharedSkillsPlan ] ++ perHarnessPlans);

  # Extract a package's name safely even when `pname` is explicitly `null`.
  pkgName =
    p:
    let
      pn = p.pname or null;
      n = p.name or null;
    in
    if builtins.isString pn && pn != "" then
      pn
    else if builtins.isString n then
      n
    else
      "";

  # Check whether any package in `pkgList` matches a harness's `detectPackages` names.
  detectEnabledHarnesses =
    pkgList:
    let
      names = map pkgName pkgList;
    in
    lib.mapAttrs (_: adapter: lib.any (n: builtins.elem n names) adapter.detectPackages) harnesses;
in
{
  inherit
    harnesses
    builtinSkills
    renderRules
    mkCommandSkill
    collectSkillsDir
    mkPlan
    detectEnabledHarnesses
    ;
}
