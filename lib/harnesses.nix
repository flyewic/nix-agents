# Built-in harness adapters for nix-agents (12 harnesses).
# Each adapter describes how global rules, skills, commands, MCP servers, and
# settings project into that harness's native home/XDG paths.
{ lib }:
let
  # Validate that an MCP server defines either `command` or `url`.
  assertValidMcp =
    name: srv:
    let
      hasCmd = (srv.command or null) != null;
      hasUrl = (srv.url or null) != null;
    in
    if !hasCmd && !hasUrl then
      throw "nix-agents: MCP server '${name}' must set either 'command' or 'url'"
    else
      srv;

  # Standard MCP JSON shape (Antigravity, Cursor, Windsurf, Kiro).
  toStandardMcp =
    name: rawSrv:
    let
      srv = assertValidMcp name rawSrv;
    in
    if (srv.url or null) != null then
      {
        type = srv.type or "http";
        url = srv.url;
      }
      // lib.optionalAttrs ((srv.headers or { }) != { }) { inherit (srv) headers; }
      // lib.optionalAttrs (srv.disabled or false) { disabled = true; }
    else
      {
        command = srv.command;
      }
      // lib.optionalAttrs ((srv.args or [ ]) != [ ]) { inherit (srv) args; }
      // lib.optionalAttrs ((srv.env or { }) != { }) { inherit (srv) env; }
      // lib.optionalAttrs (srv.disabled or false) { disabled = true; };

  # Gemini CLI `settings.json` MCP shape (`httpUrl` for streamable HTTP, `url` for SSE).
  toGeminiMcp =
    name: rawSrv:
    let
      srv = assertValidMcp name rawSrv;
    in
    if (srv.url or null) != null then
      {
        httpUrl = srv.url;
      }
      // lib.optionalAttrs ((srv.headers or { }) != { }) { inherit (srv) headers; }
    else
      {
        command = srv.command;
      }
      // lib.optionalAttrs ((srv.args or [ ]) != [ ]) { inherit (srv) args; }
      // lib.optionalAttrs ((srv.env or { }) != { }) { inherit (srv) env; };

  # OpenCode 2.x MCP schema (`opencode.json` -> `mcp.servers.<name>`).
  toOpenCodeMcp =
    name: rawSrv:
    let
      srv = assertValidMcp name rawSrv;
    in
    if (srv.url or null) != null then
      {
        type = "remote";
        url = srv.url;
      }
      // lib.optionalAttrs ((srv.headers or { }) != { }) { inherit (srv) headers; }
      // lib.optionalAttrs (srv.disabled or false) { disabled = true; }
    else
      {
        type = "local";
        command = [ srv.command ] ++ (srv.args or [ ]);
      }
      // lib.optionalAttrs ((srv.env or { }) != { }) { environment = srv.env; }
      // lib.optionalAttrs (srv.disabled or false) { disabled = true; };

  # Codex / Grok TOML MCP schema (`mcp_servers.<name>`).
  toCodexMcp =
    name: rawSrv:
    let
      srv = assertValidMcp name rawSrv;
    in
    if (srv.url or null) != null then
      {
        url = srv.url;
      }
      // lib.optionalAttrs ((srv.headers or { }) != { }) { http_headers = srv.headers; }
      // lib.optionalAttrs (srv.disabled or false) { enabled = false; }
    else
      {
        command = srv.command;
      }
      // lib.optionalAttrs ((srv.args or [ ]) != [ ]) { inherit (srv) args; }
      // lib.optionalAttrs ((srv.env or { }) != { }) { inherit (srv) env; }
      // lib.optionalAttrs (srv.disabled or false) { enabled = false; };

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

  toPrettyJson = v: builtins.toJSON v + "\n";

  # Pure-Nix YAML serializer (for harnesses like oh-my-pi whose config is YAML).
  # Strings are JSON-quoted so YAML reserved words (yes/no/on/off), colons, and
  # multiline strings always round-trip safely.
  yamlKey = k: if builtins.match "^[A-Za-z0-9_-]+$" k != null then k else builtins.toJSON k;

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

  cursorRuleWrap = text: ''
    ---
    description: Global agent rules managed by nix-agents
    alwaysApply: true
    ---

    ${text}'';
in
{
  claude = {
    name = "claude";
    detectPackages = [
      "claude-code"
      "claude"
    ];
    rulesTarget = {
      scope = "home";
      path = ".claude/CLAUDE.md";
    };
    skillsDir = {
      scope = "home";
      path = ".claude/skills";
    };
    commandsDir = {
      scope = "home";
      path = ".claude/commands";
    };
    settingsTarget = {
      scope = "home";
      path = ".claude/settings.json";
      format = toPrettyJson;
    };
    # Claude Code stores user-scope MCP servers inside `~/.claude.json` alongside
    # mutable session/auth state, so nix-agents intentionally does not overwrite it.
    mcpTarget = null;
  };

  opencode = {
    name = "opencode";
    detectPackages = [
      "opencode"
      "opencode-desktop"
    ];
    rulesTarget = {
      scope = "xdgConfig";
      path = "opencode/AGENTS.md";
    };
    skillsDir = {
      scope = "xdgConfig";
      path = "opencode/skills";
    };
    commandsDir = {
      scope = "xdgConfig";
      path = "opencode/commands";
    };
    settingsTarget = {
      scope = "xdgConfig";
      path = "opencode/opencode.json";
      mergeMcp =
        settings: servers:
        if servers == { } then
          settings
        else
          lib.recursiveUpdate { mcp.servers = lib.mapAttrs toOpenCodeMcp servers; } settings;
      format = toPrettyJson;
    };
  };

  antigravity = {
    name = "antigravity";
    detectPackages = [
      "antigravity-ide"
      "antigravity-cli"
      "antigravity"
    ];
    rulesTarget = {
      scope = "home";
      path = ".gemini/config/GEMINI.md";
    };
    skillsDir = {
      scope = "home";
      path = ".gemini/config/skills";
    };
    commandsDir = null;
    settingsTarget = {
      scope = "home";
      path = ".gemini/antigravity-cli/settings.json";
      format = toPrettyJson;
    };
    mcpTarget = {
      scope = "home";
      path = ".gemini/config/mcp_config.json";
      wrap = servers: { mcpServers = lib.mapAttrs toStandardMcp servers; };
      format = toPrettyJson;
    };
  };

  gemini = {
    name = "gemini";
    detectPackages = [
      "gemini-cli"
      "gemini-cli-bin"
    ];
    rulesTarget = {
      scope = "home";
      path = ".gemini/GEMINI.md";
    };
    skillsDir = {
      scope = "home";
      path = ".gemini/skills";
    };
    commandsDir = {
      scope = "home";
      path = ".gemini/commands";
    };
    settingsTarget = {
      scope = "home";
      path = ".gemini/settings.json";
      mergeMcp =
        settings: servers:
        if servers == { } then
          settings
        else
          let
            excluded = builtins.attrNames (lib.filterAttrs (_: s: s.disabled or false) servers);
            mcpBlock = {
              mcpServers = lib.mapAttrs toGeminiMcp servers;
            }
            // lib.optionalAttrs (excluded != [ ]) { mcp.excluded = excluded; };
          in
          lib.recursiveUpdate mcpBlock settings;
      format = toPrettyJson;
    };
  };

  codex = {
    name = "codex";
    detectPackages = [
      "codex"
      "openai-codex"
    ];
    rulesTarget = {
      scope = "home";
      path = ".codex/AGENTS.md";
    };
    skillsDir = {
      scope = "home";
      path = ".codex/skills";
    };
    # Codex v0.117+ replaced `.codex/prompts` with Agent Skills (`SKILL.md`).
    commandsDir = null;
    settingsTarget = {
      scope = "home";
      path = ".codex/config.toml";
      mergeMcp =
        settings: servers:
        if servers == { } then
          settings
        else
          lib.recursiveUpdate { mcp_servers = lib.mapAttrs toCodexMcp servers; } settings;
      format = toToml;
    };
  };

  cursor = {
    name = "cursor";
    detectPackages = [
      "cursor"
      "code-cursor"
    ];
    rulesTarget = {
      scope = "home";
      path = ".cursor/rules/global.mdc";
      transform = cursorRuleWrap;
    };
    skillsDir = {
      scope = "home";
      path = ".cursor/skills";
    };
    commandsDir = {
      scope = "home";
      path = ".cursor/commands";
    };
    settingsTarget = null;
    mcpTarget = {
      scope = "home";
      path = ".cursor/mcp.json";
      wrap = servers: { mcpServers = lib.mapAttrs toStandardMcp servers; };
      format = toPrettyJson;
    };
  };

  windsurf = {
    name = "windsurf";
    detectPackages = [ "windsurf" ];
    rulesTarget = {
      scope = "home";
      path = ".codeium/windsurf/memories/global_rules.md";
    };
    skillsDir = {
      scope = "home";
      path = ".codeium/windsurf/skills";
    };
    commandsDir = null;
    settingsTarget = null;
    mcpTarget = {
      scope = "home";
      path = ".codeium/windsurf/mcp_config.json";
      wrap = servers: { mcpServers = lib.mapAttrs toStandardMcp servers; };
      format = toPrettyJson;
    };
  };

  pi = {
    name = "pi";
    detectPackages = [
      "pi"
      "pi-coding-agent"
    ];
    rulesTarget = {
      scope = "home";
      path = ".pi/agent/AGENTS.md";
    };
    skillsDir = {
      scope = "home";
      path = ".pi/agent/skills";
    };
    commandsDir = {
      scope = "home";
      path = ".pi/agent/prompts";
    };
    settingsTarget = {
      scope = "home";
      path = ".pi/agent/settings.json";
      format = toPrettyJson;
    };
  };

  omp = {
    name = "omp";
    detectPackages = [
      "omp"
      "oh-my-pi"
    ];
    rulesTarget = {
      scope = "home";
      path = ".omp/agent/AGENTS.md";
    };
    skillsDir = {
      scope = "home";
      path = ".omp/agent/skills";
    };
    commandsDir = {
      scope = "home";
      path = ".omp/agent/prompts";
    };
    settingsTarget = {
      scope = "home";
      path = ".omp/agent/config.yml";
      format = toYaml;
    };
  };

  grok = {
    name = "grok";
    detectPackages = [
      "grok"
      "grok-cli"
    ];
    rulesTarget = {
      scope = "home";
      path = ".grok/AGENTS.md";
    };
    skillsDir = {
      scope = "home";
      path = ".grok/skills";
    };
    commandsDir = null;
    settingsTarget = {
      scope = "home";
      path = ".grok/config.toml";
      mergeMcp =
        settings: servers:
        if servers == { } then
          settings
        else
          lib.recursiveUpdate { mcp_servers = lib.mapAttrs toCodexMcp servers; } settings;
      format = toToml;
    };
  };

  kiro = {
    name = "kiro";
    detectPackages = [
      "kiro"
      "kiro-cli"
    ];
    rulesTarget = {
      scope = "home";
      path = ".kiro/steering/global.md";
    };
    skillsDir = {
      scope = "home";
      path = ".kiro/skills";
    };
    commandsDir = null;
    settingsTarget = null;
    mcpTarget = {
      scope = "home";
      path = ".kiro/settings/mcp.json";
      wrap = servers: { mcpServers = lib.mapAttrs toStandardMcp servers; };
      format = toPrettyJson;
    };
  };

  amp = {
    name = "amp";
    detectPackages = [
      "amp"
      "amp-cli"
    ];
    rulesTarget = {
      scope = "home";
      path = ".config/amp/AGENTS.md";
    };
    skillsDir = {
      scope = "xdgConfig";
      path = "amp/skills";
    };
    commandsDir = null;
    settingsTarget = {
      scope = "xdgConfig";
      path = "amp/settings.json";
      mergeMcp =
        settings: servers:
        if servers == { } then
          settings
        else
          lib.recursiveUpdate { "amp.mcpServers" = lib.mapAttrs toStandardMcp servers; } settings;
      format = toPrettyJson;
    };
  };
}
