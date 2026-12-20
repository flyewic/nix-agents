{ lib }:
let
  harnesses = import ./harnesses.nix { inherit lib; };

  # Trim trailing newlines from a string.
  trimTrailingNewlines =
    s:
    let
      len = builtins.stringLength s;
    in
    if len > 0 && builtins.substring (len - 1) 1 s == "\n" then
      trimTrailingNewlines (builtins.substring 0 (len - 1) s)
    else
      s;

  # Resolve a rule entry (path, string, or { path | text }) into text.
  readRule =
    entry:
    if builtins.isPath entry then
      builtins.readFile entry
    else if builtins.isString entry then
      entry
    else if builtins.isAttrs entry && entry ? path then
      builtins.readFile entry.path
    else if builtins.isAttrs entry && entry ? text then
      entry.text
    else
      throw "nix-agents: rule entry must be a path, string, or { path | text } attrset";

  # Render a list of rules into one markdown document.
  renderRules =
    rules:
    let
      parts = builtins.filter (s: s != "") (map (r: trimTrailingNewlines (readRule r)) rules);
    in
    if parts == [ ] then "" else (lib.concatStringsSep "\n\n" parts) + "\n";

  # Convert a command entry (path or string) into a file spec.
  commandSpec =
    entry:
    if builtins.isPath entry then
      { source = entry; }
    else if builtins.isString entry then
      { text = entry; }
    else
      throw "nix-agents: command entry must be a path or string";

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
      enabledHarnesses = lib.filterAttrs (
        name: hcfg: (hcfg.enable or false) && (harnesses ? ${name})
      ) harnessConfigs;

      hasAnyHarness = enabledHarnesses != { };

      # Shared cross-harness skills at ~/.agents/skills/<name>.
      sharedSkillsPlan =
        if sharedSkills && hasAnyHarness && skills != { } then
          {
            homeFiles = lib.mapAttrs' (
              skillName: src: lib.nameValuePair ".agents/skills/${skillName}" { source = src; }
            ) skills;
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
          allSkills = skills // (hcfg.extraSkills or { });
          allCommands = commands // (hcfg.extraCommands or { });
          allMcp = mcpServers // (hcfg.extraMcpServers or { });
          settings = hcfg.settings or { };
          mutableSettings = hcfg.mutableSettings or true;
          rulesText = renderRules allRules;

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
                  cmdName: entry:
                  let
                    fileName = if lib.hasSuffix ".md" cmdName then cmdName else "${cmdName}.md";
                  in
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

  # Check whether any package in `pkgList` matches a harness's `detectPackages` names.
  detectEnabledHarnesses =
    pkgList:
    let
      names = map (p: p.pname or p.name or "") pkgList;
    in
    lib.mapAttrs (_: adapter: lib.any (n: builtins.elem n names) adapter.detectPackages) harnesses;
in
{
  inherit
    harnesses
    renderRules
    mkPlan
    detectEnabledHarnesses
    ;
}
