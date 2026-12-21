{
  lib,
  pkgs,
  agentsLib,
}:
let
  inherit (agentsLib) renderRules mkPlan detectEnabledHarnesses;

  fails = expr: !(builtins.tryEval (builtins.deepSeq expr expr)).success;
  dummySkill = ../README.md;

  sampleMcp = {
    docs = {
      command = "npx";
      args = [
        "-y"
        "@example/docs-mcp"
      ];
      env = {
        "LOG.LEVEL" = "warn";
      };
    };
    remoteApi = {
      url = "https://mcp.example.com/sse";
      headers = {
        "Content-Type" = "application/json";
        "X Custom" = "ok";
      };
      disabled = true;
    };
  };

  allEnabledPlan = mkPlan {
    rules = [
      "# Global Rule\r\nBe concise.\r\n\r\n"
      { text = "## Git\nUse imperative commits."; }
    ];
    skills = {
      worktrunk = dummySkill;
    };
    commands = {
      "review.md" = "# Global Review";
    };
    mcpServers = sampleMcp;
    harnessConfigs = {
      claude = {
        enable = true;
        extraRules = [ "Claude-specific note." ];
        extraCommands.review = "# Claude Override";
        settings = {
          alwaysThinkingEnabled = true;
        };
      };
      opencode = {
        enable = true;
        extraMcpServers.docs.disabled = true;
        settings = {
          theme = "dark";
        };
      };
      antigravity = {
        enable = true;
        settings = {
          altScreenMode = "always";
          toolPermission = "always-proceed";
        };
      };
      gemini = {
        enable = true;
      };
      codex = {
        enable = true;
        settings = {
          model = "o3";
          "dotted.key" = "val";
          nullable = null;
          empty_table = { };
        };
      };
      cursor = {
        enable = true;
      };
      windsurf = {
        enable = true;
      };
      pi = {
        enable = true;
      };
      omp = {
        enable = true;
        settings = {
          setupVersion = 3;
          theme.dark = "anthracite";
          update.auto = false;
          tags = [
            "a"
            "b"
          ];
        };
      };
      grok = {
        enable = true;
      };
      kiro = {
        enable = true;
      };
      amp = {
        enable = true;
      };
    };
  };

  # Test Hjem module with duplicate import (deduped via `key`) + autoDetect + builtin skill.
  hjemMod = import ../modules/hjem.nix { inherit agentsLib; };
  hjemEval = lib.evalModules {
    modules = [
      hjemMod
      hjemMod
      {
        options = {
          packages = lib.mkOption {
            type = lib.types.listOf lib.types.anything;
            default = [ ];
          };
          files = lib.mkOption {
            type = lib.types.attrsOf (
              lib.types.submodule {
                options = {
                  text = lib.mkOption {
                    type = lib.types.nullOr lib.types.lines;
                    default = null;
                  };
                  source = lib.mkOption {
                    type = lib.types.nullOr lib.types.path;
                    default = null;
                  };
                  type = lib.mkOption {
                    type = lib.types.str;
                    default = "symlink";
                  };
                };
              }
            );
            default = { };
          };
          xdg.config.files = lib.mkOption {
            type = lib.types.attrsOf (
              lib.types.submodule {
                options = {
                  text = lib.mkOption {
                    type = lib.types.nullOr lib.types.lines;
                    default = null;
                  };
                  source = lib.mkOption {
                    type = lib.types.nullOr lib.types.path;
                    default = null;
                  };
                  type = lib.mkOption {
                    type = lib.types.str;
                    default = "symlink";
                  };
                };
              }
            );
            default = { };
          };
        };
        config = {
          packages = [ { pname = "opencode"; } ];
          agents = {
            builtinSkills.nixAgents.enable = true;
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

  # Test NixOS module when Hjem is NOT imported (must not fail with missing `hjem` option).
  nixosNoHjemEval = lib.evalModules {
    modules = [ (import ../modules/nixos.nix { inherit agentsLib; }) ];
  };

  # Test Hjem autoCollectSkills + commandSkills + NixOS systemPackages forwarding.
  fakeSkillPkg = pkgs.runCommand "fake-skill-pkg" { } ''
    mkdir -p $out/share/skills/demo/demo
    printf '# demo\n' > $out/share/skills/demo/demo/SKILL.md
  '';
  fakeCli = pkgs.writeShellScriptBin "fake-cli" ''
    printf '# Fake CLI\n'
  '';
  hjemCollectEval = lib.evalModules {
    specialArgs = { inherit pkgs; };
    modules = [
      hjemMod
      {
        options = {
          packages = lib.mkOption {
            type = lib.types.listOf lib.types.anything;
            default = [ ];
          };
          files = lib.mkOption {
            type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
            default = { };
          };
          xdg.config.files = lib.mkOption {
            type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
            default = { };
          };
        };
        config = {
          agents = {
            autoCollectSkills = true;
            _systemPackages = [ fakeSkillPkg ];
            commandSkills.fake-cli = {
              package = fakeCli;
              description = "CLI skill";
            };
            harnesses.claude.enable = true;
            harnesses.gemini = {
              enable = true;
              extraSkills.only-gemini = dummySkill;
            };
          };
        };
      }
    ];
  };
in
lib.runTests {
  testRenderRulesCrlfAndEmpty = {
    expr = renderRules [
      "Line A\r\n\r\n"
      ""
      { text = "Line B\r\n"; }
    ];
    expected = "Line A\n\nLine B\n";
  };

  testAll12HarnessesSkillsAndRules = {
    expr = {
      shared = allEnabledPlan.homeFiles ? ".agents/skills/worktrunk";
      claude = allEnabledPlan.homeFiles ? ".claude/CLAUDE.md";
      opencode = allEnabledPlan.xdgConfigFiles ? "opencode/AGENTS.md";
      antigravity = allEnabledPlan.homeFiles ? ".gemini/config/GEMINI.md";
      gemini = allEnabledPlan.homeFiles ? ".gemini/GEMINI.md";
      codex = allEnabledPlan.homeFiles ? ".codex/AGENTS.md";
      cursor = lib.hasInfix "alwaysApply: true" allEnabledPlan.homeFiles.".cursor/rules/global.mdc".text;
      windsurf = allEnabledPlan.homeFiles ? ".codeium/windsurf/memories/global_rules.md";
      pi = allEnabledPlan.homeFiles ? ".pi/agent/AGENTS.md";
      omp = allEnabledPlan.homeFiles ? ".omp/agent/AGENTS.md";
      grok = allEnabledPlan.homeFiles ? ".grok/AGENTS.md";
      kiro = allEnabledPlan.homeFiles ? ".kiro/steering/global.md";
      amp = allEnabledPlan.homeFiles ? ".config/amp/AGENTS.md";
    };
    expected = {
      shared = true;
      claude = true;
      opencode = true;
      antigravity = true;
      gemini = true;
      codex = true;
      cursor = true;
      windsurf = true;
      pi = true;
      omp = true;
      grok = true;
      kiro = true;
      amp = true;
    };
  };

  testCommandOverrideNormalization = {
    expr = allEnabledPlan.homeFiles.".claude/commands/review.md".text;
    expected = "# Claude Override";
  };

  testMcpSchemasAndDeepMerge = {
    expr =
      let
        openCodeCfg = builtins.fromJSON allEnabledPlan.xdgConfigFiles."opencode/opencode.json".text;
        antiMcp = builtins.fromJSON allEnabledPlan.homeFiles.".gemini/config/mcp_config.json".text;
        geminiCfg = builtins.fromJSON allEnabledPlan.homeFiles.".gemini/settings.json".text;
        cursorMcp = builtins.fromJSON allEnabledPlan.homeFiles.".cursor/mcp.json".text;
        ampCfg = builtins.fromJSON allEnabledPlan.xdgConfigFiles."amp/settings.json".text;
      in
      {
        claudeDoesNotClobberMcp = !(allEnabledPlan.homeFiles ? ".claude/mcp.json");
        openCode2xCmd = openCodeCfg.mcp.servers.docs.command;
        openCodeDeepMergeDisabled = openCodeCfg.mcp.servers.docs.disabled;
        antiRemoteType = antiMcp.mcpServers.remoteApi.type;
        geminiRemoteHttpUrl = geminiCfg.mcpServers.remoteApi.httpUrl;
        geminiExcluded = geminiCfg.mcp.excluded;
        cursorLocalCmd = cursorMcp.mcpServers.docs.command;
        ampRemoteUrl = ampCfg."amp.mcpServers".remoteApi.url;
      };
    expected = {
      claudeDoesNotClobberMcp = true;
      openCode2xCmd = [
        "npx"
        "-y"
        "@example/docs-mcp"
      ];
      openCodeDeepMergeDisabled = true;
      antiRemoteType = "http";
      geminiRemoteHttpUrl = "https://mcp.example.com/sse";
      geminiExcluded = [ "remoteApi" ];
      cursorLocalCmd = "npx";
      ampRemoteUrl = "https://mcp.example.com/sse";
    };
  };

  testCodexTomlEdgeCases = {
    expr =
      let
        toml = allEnabledPlan.homeFiles.".codex/config.toml".text;
      in
      {
        quotedScalarKey = lib.hasInfix ''"dotted.key" = "val"'' toml;
        quotedEnvKey = lib.hasInfix ''"LOG.LEVEL" = "warn"'' toml;
        bareHeaderKey = lib.hasInfix ''Content-Type = "application/json"'' toml;
        quotedHeaderKey = lib.hasInfix ''"X Custom" = "ok"'' toml;
        emptyTableKept = lib.hasInfix "[empty_table]" toml;
        nullStripped = !(lib.hasInfix "nullable" toml);
        singleTrailingNewline = lib.hasSuffix "\n" toml && !(lib.hasSuffix "\n\n" toml);
      };
    expected = {
      quotedScalarKey = true;
      quotedEnvKey = true;
      bareHeaderKey = true;
      quotedHeaderKey = true;
      emptyTableKept = true;
      nullStripped = true;
      singleTrailingNewline = true;
    };
  };

  testAntigravityAndOmpSettings = {
    expr =
      let
        agyCfg = builtins.fromJSON allEnabledPlan.homeFiles.".gemini/antigravity-cli/settings.json".text;
        ompYaml = allEnabledPlan.homeFiles.".omp/agent/config.yml".text;
      in
      {
        agyAltScreen = agyCfg.altScreenMode;
        agyMutable = allEnabledPlan.homeFiles.".gemini/antigravity-cli/settings.json".mutable;
        ompHasVersion = lib.hasInfix "setupVersion: 3" ompYaml;
        ompHasNestedTheme = lib.hasInfix "theme:\n  dark: \"anthracite\"" ompYaml;
        ompHasBool = lib.hasInfix "auto: false" ompYaml;
        ompHasList = lib.hasInfix "tags:\n  - \"a\"\n  - \"b\"" ompYaml;
      };
    expected = {
      agyAltScreen = "always";
      agyMutable = true;
      ompHasVersion = true;
      ompHasNestedTheme = true;
      ompHasBool = true;
      ompHasList = true;
    };
  };

  testDetectPackagesAndNullPname = {
    expr = detectEnabledHarnesses [
      {
        pname = null;
        name = "opencode";
      }
      { pname = "antigravity-ide"; }
      { pname = "gemini-cli-bin"; }
      { pname = "kiro-cli"; }
    ];
    expected = {
      amp = false;
      antigravity = true;
      claude = false;
      codex = false;
      cursor = false;
      gemini = true;
      grok = false;
      kiro = true;
      omp = false;
      opencode = true;
      pi = false;
      windsurf = false;
    };
  };

  testHjemDedupAutoDetectAndBuiltinSkill = {
    expr = {
      opencodeEnabled = hjemEval.config.agents.harnesses.opencode.enable;
      settingsCopied = hjemEval.config.xdg.config.files."opencode/opencode.json".type == "copy";
      # Duplicate import must NOT concatenate `text` twice.
      rulesNotDuplicated = hjemEval.config.xdg.config.files."opencode/AGENTS.md".text == "# Rule 1\n";
      builtinSkillInstalled = hjemEval.config.files ? ".agents/skills/nix-agents";
    };
    expected = {
      opencodeEnabled = true;
      settingsCopied = true;
      rulesNotDuplicated = true;
      builtinSkillInstalled = true;
    };
  };

  testNixosWithoutHjemEvaluatesCleanly = {
    expr = nixosNoHjemEval.config;
    expected = { };
  };

  testErrorOnInvalidSkillName = {
    expr = fails (mkPlan {
      skills."../escape" = dummySkill;
      harnessConfigs.claude.enable = true;
    });
    expected = true;
  };

  testErrorOnEmptyMcpServer = {
    expr = fails (mkPlan {
      mcpServers.broken = {
        command = null;
        url = null;
      };
      harnessConfigs.opencode.enable = true;
    });
    expected = true;
  };

  testAutoCollectAndCommandSkills = {
    expr = {
      sharedMerged = hjemCollectEval.config.files ? ".agents/skills";
      claudeSharesMerged =
        hjemCollectEval.config.files.".claude/skills".source
        == hjemCollectEval.config.files.".agents/skills".source;
      geminiHasOwnMerged =
        hjemCollectEval.config.files.".gemini/skills".source
        != hjemCollectEval.config.files.".agents/skills".source;
    };
    expected = {
      sharedMerged = true;
      claudeSharesMerged = true;
      geminiHasOwnMerged = true;
    };
  };
}
