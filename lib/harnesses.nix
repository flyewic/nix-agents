# Built-in harness adapters for nix-agents (12 harnesses).
# Each adapter describes how global rules, skills, commands, MCP servers, and
# settings project into that harness's native home/XDG paths.
{ lib }:
let
  formats = import ./formats.nix { inherit lib; };
  mcp = import ./mcp.nix { inherit lib; };

  home = path: {
    scope = "home";
    inherit path;
  };

  xdg = path: {
    scope = "xdgConfig";
    inherit path;
  };

  standardMcpTarget =
    target:
    target
    // {
      wrap = servers: { mcpServers = lib.mapAttrs mcp.toStandardMcp servers; };
      format = formats.toJson;
    };

  mkMergeMcp =
    mkBlock: settings: servers:
    if servers == { } then settings else lib.recursiveUpdate (mkBlock servers) settings;

  mkHarness =
    name: def:
    {
      inherit name;
      commandsDir = null;
      settingsTarget = null;
      mcpTarget = null;
    }
    // def;

  cursorRuleWrap = text: ''
    ---
    description: Global agent rules managed by nix-agents
    alwaysApply: true
    ---

    ${text}'';

  codexMergeMcp = mkMergeMcp (servers: {
    mcp_servers = lib.mapAttrs mcp.toCodexMcp servers;
  });
in
lib.mapAttrs mkHarness {
  claude = {
    detectPackages = [
      "claude-code"
      "claude"
    ];
    rulesTarget = home ".claude/CLAUDE.md";
    skillsDir = home ".claude/skills";
    commandsDir = home ".claude/commands";
    settingsTarget = home ".claude/settings.json" // {
      format = formats.toJson;
    };
    # Claude Code stores user-scope MCP servers inside `~/.claude.json` alongside
    # mutable session/auth state, so nix-agents intentionally does not overwrite it.
    mcpTarget = null;
  };

  opencode = {
    detectPackages = [
      "opencode"
      "opencode-desktop"
    ];
    rulesTarget = xdg "opencode/AGENTS.md";
    skillsDir = xdg "opencode/skills";
    commandsDir = xdg "opencode/commands";
    settingsTarget = xdg "opencode/opencode.json" // {
      mergeMcp = mkMergeMcp (servers: {
        mcp.servers = lib.mapAttrs mcp.toOpenCodeMcp servers;
      });
      format = formats.toJson;
    };
  };

  antigravity = {
    detectPackages = [
      "antigravity-ide"
      "antigravity-cli"
      "antigravity"
    ];
    rulesTarget = home ".gemini/config/GEMINI.md";
    skillsDir = home ".gemini/config/skills";
    settingsTarget = home ".gemini/antigravity-cli/settings.json" // {
      format = formats.toJson;
    };
    mcpTarget = standardMcpTarget (home ".gemini/config/mcp_config.json");
  };

  gemini = {
    detectPackages = [
      "gemini-cli"
      "gemini-cli-bin"
    ];
    rulesTarget = home ".gemini/GEMINI.md";
    skillsDir = home ".gemini/skills";
    commandsDir = home ".gemini/commands";
    settingsTarget = home ".gemini/settings.json" // {
      mergeMcp = mkMergeMcp (
        servers:
        let
          excluded = builtins.attrNames (lib.filterAttrs (_: s: s.disabled or false) servers);
        in
        {
          mcpServers = lib.mapAttrs mcp.toGeminiMcp servers;
        }
        // lib.optionalAttrs (excluded != [ ]) { mcp.excluded = excluded; }
      );
      format = formats.toJson;
    };
  };

  codex = {
    detectPackages = [
      "codex"
      "openai-codex"
    ];
    rulesTarget = home ".codex/AGENTS.md";
    skillsDir = home ".codex/skills";
    # Codex v0.117+ replaced `.codex/prompts` with Agent Skills (`SKILL.md`).
    settingsTarget = home ".codex/config.toml" // {
      mergeMcp = codexMergeMcp;
      format = formats.toToml;
    };
  };

  cursor = {
    detectPackages = [
      "cursor"
      "code-cursor"
    ];
    rulesTarget = home ".cursor/rules/global.mdc" // {
      transform = cursorRuleWrap;
    };
    skillsDir = home ".cursor/skills";
    commandsDir = home ".cursor/commands";
    mcpTarget = standardMcpTarget (home ".cursor/mcp.json");
  };

  windsurf = {
    detectPackages = [ "windsurf" ];
    rulesTarget = home ".codeium/windsurf/memories/global_rules.md";
    skillsDir = home ".codeium/windsurf/skills";
    mcpTarget = standardMcpTarget (home ".codeium/windsurf/mcp_config.json");
  };

  pi = {
    detectPackages = [
      "pi"
      "pi-coding-agent"
    ];
    rulesTarget = home ".pi/agent/AGENTS.md";
    skillsDir = home ".pi/agent/skills";
    commandsDir = home ".pi/agent/prompts";
    settingsTarget = home ".pi/agent/settings.json" // {
      format = formats.toJson;
    };
  };

  omp = {
    detectPackages = [
      "omp"
      "oh-my-pi"
    ];
    rulesTarget = home ".omp/agent/AGENTS.md";
    skillsDir = home ".omp/agent/skills";
    commandsDir = home ".omp/agent/prompts";
    settingsTarget = home ".omp/agent/config.yml" // {
      format = formats.toYaml;
    };
  };

  grok = {
    detectPackages = [
      "grok"
      "grok-cli"
    ];
    rulesTarget = home ".grok/AGENTS.md";
    skillsDir = home ".grok/skills";
    settingsTarget = home ".grok/config.toml" // {
      mergeMcp = codexMergeMcp;
      format = formats.toToml;
    };
  };

  kiro = {
    detectPackages = [
      "kiro"
      "kiro-cli"
    ];
    rulesTarget = home ".kiro/steering/global.md";
    skillsDir = home ".kiro/skills";
    mcpTarget = standardMcpTarget (home ".kiro/settings/mcp.json");
  };

  amp = {
    detectPackages = [
      "amp"
      "amp-cli"
    ];
    rulesTarget = home ".config/amp/AGENTS.md";
    skillsDir = xdg "amp/skills";
    settingsTarget = xdg "amp/settings.json" // {
      mergeMcp = mkMergeMcp (servers: {
        "amp.mcpServers" = lib.mapAttrs mcp.toStandardMcp servers;
      });
      format = formats.toJson;
    };
  };
}
