# Built-in harness adapters for nix-agents.
# Each adapter describes how global rules, skills, commands, MCP servers, and
# settings project into that harness's native home/XDG paths.
{ lib }:
let
  # Normalize an MCP server spec into standard Claude/Cursor/Gemini JSON shape.
  toStandardMcp =
    _name: srv:
    if (srv.url or null) != null then
      {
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

  # OpenCode MCP schema (`opencode.json` -> `mcp.<name>`).
  toOpenCodeMcp =
    _name: srv:
    if (srv.url or null) != null then
      {
        type = "remote";
        url = srv.url;
        enabled = !(srv.disabled or false);
      }
      // lib.optionalAttrs ((srv.headers or { }) != { }) { inherit (srv) headers; }
    else
      {
        type = "local";
        command = [ srv.command ] ++ (srv.args or [ ]);
        enabled = !(srv.disabled or false);
      }
      // lib.optionalAttrs ((srv.env or { }) != { }) { environment = srv.env; };

  # Codex TOML MCP schema (`~/.codex/config.toml` -> `mcp_servers.<name>`).
  toCodexMcp =
    _name: srv:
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

  # Minimal pure-Nix TOML encoder for simple Codex config tables.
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
      "{ ${lib.concatStringsSep ", " (lib.mapAttrsToList (k: val: "${k} = ${toTomlValue val}") v)} }"
    else
      throw "nix-agents: unsupported TOML value type (${builtins.typeOf v})";

  toTomlSection =
    prefix: attrs:
    let
      scalars = lib.filterAttrs (_: v: !(builtins.isAttrs v)) attrs;
      tables = lib.filterAttrs (_: v: builtins.isAttrs v) attrs;
      header = lib.optionalString (prefix != "" && scalars != { }) "[${prefix}]\n";
      scalarLines = lib.concatStringsSep "\n" (
        lib.mapAttrsToList (k: v: "${k} = ${toTomlValue v}") scalars
      );
      body = if scalars == { } then "" else header + scalarLines + "\n";
      subTables = lib.concatStringsSep "\n" (
        lib.filter (s: s != "") (
          lib.mapAttrsToList (
            k: v:
            let
              key = if builtins.match "^[A-Za-z0-9_-]+$" k != null then k else builtins.toJSON k;
              nextPrefix = if prefix == "" then key else "${prefix}.${key}";
            in
            toTomlSection nextPrefix v
          ) tables
        )
      );
    in
    lib.concatStringsSep "\n" (
      lib.filter (s: s != "") [
        body
        subTables
      ]
    );

  toPrettyJson = v: builtins.toJSON v + "\n";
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
    mcpTarget = {
      scope = "home";
      path = ".claude/mcp.json";
      wrap = servers: { mcpServers = lib.mapAttrs toStandardMcp servers; };
      format = toPrettyJson;
    };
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
          lib.recursiveUpdate { mcp = lib.mapAttrs toOpenCodeMcp servers; } settings;
      format = toPrettyJson;
    };
  };

  antigravity = {
    name = "antigravity";
    detectPackages = [
      "antigravity"
      "antigravity-cli"
      "gemini-cli"
    ];
    rulesTarget = {
      scope = "home";
      path = ".gemini/GEMINI.md";
    };
    skillsDir = {
      scope = "home";
      path = ".gemini/config/skills";
    };
    commandsDir = null;
    settingsTarget = {
      scope = "home";
      path = ".gemini/settings.json";
      mergeMcp =
        settings: servers:
        if servers == { } then
          settings
        else
          lib.recursiveUpdate { mcpServers = lib.mapAttrs toStandardMcp servers; } settings;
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
    commandsDir = {
      scope = "home";
      path = ".codex/prompts";
    };
    settingsTarget = {
      scope = "home";
      path = ".codex/config.toml";
      mergeMcp =
        settings: servers:
        if servers == { } then
          settings
        else
          lib.recursiveUpdate { mcp_servers = lib.mapAttrs toCodexMcp servers; } settings;
      format = attrs: (toTomlSection "" attrs) + "\n";
    };
  };

  cursor = {
    name = "cursor";
    detectPackages = [
      "code-cursor"
      "cursor"
    ];
    rulesTarget = {
      scope = "home";
      path = ".cursor/AGENTS.md";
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
}
