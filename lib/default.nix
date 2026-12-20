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

  # Build the complete `{ homeFiles; xdgConfigFiles; }` projection for all enabled harnesses.
  mkPlan =
    {
      rules ? [ ],
      skills ? { },
      commands ? { },
      mcpServers ? { },
      sharedSkills ? true,
      harnessConfigs ? { },
    }:
    let
      validatedSkills = lib.mapAttrs' (k: v: lib.nameValuePair (validateName "skill" k) v) skills;

      enabledHarnesses = lib.filterAttrs (
        name: hcfg: (hcfg.enable or false) && (harnesses ? ${name})
      ) harnessConfigs;

      hasAnyHarness = enabledHarnesses != { };

      # Shared cross-harness skills at ~/.agents/skills/<name>.
      sharedSkillsPlan =
        if sharedSkills && hasAnyHarness && validatedSkills != { } then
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
          allSkills = validatedSkills // extraValidatedSkills;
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
            if adapter.skillsDir != null && allSkills != { } then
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
    mkPlan
    detectEnabledHarnesses
    ;
}
