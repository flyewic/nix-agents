{ lib, agentsLib }:
let
  inherit (agentsLib) renderRules mkPlan detectEnabledHarnesses;

  dummySkill = ../README.md;

  sampleMcp = {
    docs = {
      command = "npx";
      args = [
        "-y"
        "@example/docs-mcp"
      ];
      env = {
        LOG_LEVEL = "warn";
      };
    };
    remoteApi = {
      url = "https://mcp.example.com/sse";
      headers = {
        Authorization = "Bearer test";
      };
    };
  };

  allEnabledPlan = mkPlan {
    rules = [
      "# Global Rule\nBe concise.\n\n"
      { text = "## Git\nUse imperative commits."; }
    ];
    skills = {
      worktrunk = dummySkill;
    };
    commands = {
      review = "# Review PR\nCheck for bugs.";
    };
    mcpServers = sampleMcp;
    harnessConfigs = {
      claude = {
        enable = true;
        extraRules = [ "Claude-specific note." ];
        settings = {
          alwaysThinkingEnabled = true;
        };
      };
      opencode = {
        enable = true;
        settings = {
          theme = "dark";
        };
      };
      antigravity = {
        enable = true;
      };
      codex = {
        enable = true;
        settings = {
          model = "o3";
        };
      };
      cursor = {
        enable = true;
      };
    };
  };

  hjemEval = lib.evalModules {
    modules = [
      (import ../modules/hjem.nix { inherit agentsLib; })
      {
        options = {
          packages = lib.mkOption {
            type = lib.types.listOf lib.types.anything;
            default = [ ];
          };
          files = lib.mkOption {
            type = lib.types.attrsOf lib.types.anything;
            default = { };
          };
          xdg.config.files = lib.mkOption {
            type = lib.types.attrsOf lib.types.anything;
            default = { };
          };
        };
        config = {
          packages = [ { pname = "opencode"; } ];
          agents = {
            rules = [ "# Rule 1" ];
            skills.demo = dummySkill;
            harnesses.opencode.settings = {
              autoupdate = false;
            };
          };
        };
      }
    ];
  };
in
lib.runTests {
  testRenderRules = {
    expr = renderRules [
      "Line A\n\n"
      ""
      { text = "Line B\n"; }
    ];
    expected = "Line A\n\nLine B\n";
  };

  testSharedSkillsAndPerHarnessSkills = {
    expr = {
      shared = allEnabledPlan.homeFiles ? ".agents/skills/worktrunk";
      claude = allEnabledPlan.homeFiles ? ".claude/skills/worktrunk";
      antigravity = allEnabledPlan.homeFiles ? ".gemini/config/skills/worktrunk";
      codex = allEnabledPlan.homeFiles ? ".codex/skills/worktrunk";
      cursor = allEnabledPlan.homeFiles ? ".cursor/skills/worktrunk";
      opencode = allEnabledPlan.xdgConfigFiles ? "opencode/skills/worktrunk";
    };
    expected = {
      shared = true;
      claude = true;
      antigravity = true;
      codex = true;
      cursor = true;
      opencode = true;
    };
  };

  testRulesAndExtraRules = {
    expr = {
      claudeHasExtra =
        lib.hasInfix "Claude-specific note."
          allEnabledPlan.homeFiles.".claude/CLAUDE.md".text;
      opencodeNoExtra =
        !(lib.hasInfix "Claude-specific note." allEnabledPlan.xdgConfigFiles."opencode/AGENTS.md".text);
      geminiExists = allEnabledPlan.homeFiles ? ".gemini/GEMINI.md";
      codexExists = allEnabledPlan.homeFiles ? ".codex/AGENTS.md";
      cursorExists = allEnabledPlan.homeFiles ? ".cursor/AGENTS.md";
    };
    expected = {
      claudeHasExtra = true;
      opencodeNoExtra = true;
      geminiExists = true;
      codexExists = true;
      cursorExists = true;
    };
  };

  testCommandsProjected = {
    expr = {
      claude = allEnabledPlan.homeFiles ? ".claude/commands/review.md";
      opencode = allEnabledPlan.xdgConfigFiles ? "opencode/commands/review.md";
      codex = allEnabledPlan.homeFiles ? ".codex/prompts/review.md";
      cursor = allEnabledPlan.homeFiles ? ".cursor/commands/review.md";
    };
    expected = {
      claude = true;
      opencode = true;
      codex = true;
      cursor = true;
    };
  };

  testMcpSchemas = {
    expr =
      let
        claudeMcp = builtins.fromJSON allEnabledPlan.homeFiles.".claude/mcp.json".text;
        openCodeCfg = builtins.fromJSON allEnabledPlan.xdgConfigFiles."opencode/opencode.json".text;
        geminiCfg = builtins.fromJSON allEnabledPlan.homeFiles.".gemini/settings.json".text;
        codexToml = allEnabledPlan.homeFiles.".codex/config.toml".text;
      in
      {
        claudeLocalCmd = claudeMcp.mcpServers.docs.command;
        openCodeLocalType = openCodeCfg.mcp.docs.type;
        openCodeLocalCmd = openCodeCfg.mcp.docs.command;
        openCodeThemePreserved = openCodeCfg.theme;
        geminiRemoteUrl = geminiCfg.mcpServers.remoteApi.url;
        codexHasModel = lib.hasInfix ''model = "o3"'' codexToml;
        codexHasMcpSection = lib.hasInfix "[mcp_servers.docs]" codexToml;
      };
    expected = {
      claudeLocalCmd = "npx";
      openCodeLocalType = "local";
      openCodeLocalCmd = [
        "npx"
        "-y"
        "@example/docs-mcp"
      ];
      openCodeThemePreserved = "dark";
      geminiRemoteUrl = "https://mcp.example.com/sse";
      codexHasModel = true;
      codexHasMcpSection = true;
    };
  };

  testDetectEnabledHarnesses = {
    expr = detectEnabledHarnesses [
      { pname = "opencode"; }
      { pname = "claude-code"; }
      { pname = "ripgrep"; }
    ];
    expected = {
      antigravity = false;
      claude = true;
      codex = false;
      cursor = false;
      opencode = true;
    };
  };

  testHjemModuleAutoDetectAndCopyMutable = {
    expr = {
      opencodeEnabled = hjemEval.config.agents.harnesses.opencode.enable;
      claudeDisabled = !hjemEval.config.agents.harnesses.claude.enable;
      settingsCopied = hjemEval.config.xdg.config.files."opencode/opencode.json".type == "copy";
      rulesLinked = hjemEval.config.xdg.config.files."opencode/AGENTS.md".text == "# Rule 1\n";
      sharedSkillLinked = hjemEval.config.files ? ".agents/skills/demo";
    };
    expected = {
      opencodeEnabled = true;
      claudeDisabled = true;
      settingsCopied = true;
      rulesLinked = true;
      sharedSkillLinked = true;
    };
  };
}
