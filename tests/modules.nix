# Module evaluation tests for Hjem, Home Manager, and NixOS modules.
{
  lib,
  pkgs,
  agentsLib,
  fixtures,
}:
let
  inherit (fixtures) dummySkill hjemFileType hmFileType;

  hjemMod = import ../modules/hjem.nix { inherit agentsLib; };
  hmMod = import ../modules/home-manager.nix { inherit agentsLib; };
  nixosMod = import ../modules/nixos.nix { inherit agentsLib; };

  hjemStub = {
    options = {
      packages = lib.mkOption {
        type = lib.types.listOf lib.types.anything;
        default = [ ];
      };
      files = lib.mkOption {
        type = hjemFileType;
        default = { };
      };
      xdg.config.files = lib.mkOption {
        type = hjemFileType;
        default = { };
      };
    };
  };

  hmStub = {
    options = {
      home.packages = lib.mkOption {
        type = lib.types.listOf lib.types.anything;
        default = [ ];
      };
      home.file = lib.mkOption {
        type = hmFileType;
        default = { };
      };
      xdg.configFile = lib.mkOption {
        type = hmFileType;
        default = { };
      };
    };
  };

  # Test Hjem module with duplicate import (deduped via `key`) + autoDetect + builtin skill.
  hjemEval = lib.evalModules {
    modules = [
      hjemMod
      hjemMod
      hjemStub
      {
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

  # Test Home Manager module with duplicate import (deduped via `key`) + autoDetect + builtin skill.
  hmEval = lib.evalModules {
    modules = [
      hmMod
      hmMod
      hmStub
      {
        config = {
          home.packages = [ { pname = "claude-code"; } ];
          agents = {
            builtinSkills.nixAgents.enable = true;
            rules = [ "# HM Rule" ];
            skills.demo = dummySkill;
            harnesses.claude.settings = {
              alwaysThinkingEnabled = true;
            };
          };
        };
      }
    ];
  };

  # Test NixOS module when neither Hjem nor Home Manager is imported.
  nixosStandaloneEval = lib.evalModules {
    modules = [ nixosMod ];
  };

  # Test NixOS module forwarding into both Hjem and Home Manager when present.
  fakeSkillPkg = pkgs.runCommand "fake-skill-pkg" { } ''
    mkdir -p $out/share/skills/demo/demo
    printf '# demo\n' > $out/share/skills/demo/demo/SKILL.md
  '';

  nixosForwardEval = lib.evalModules {
    modules = [
      nixosMod
      {
        options = {
          environment.systemPackages = lib.mkOption {
            type = lib.types.listOf lib.types.anything;
            default = [ ];
          };
          hjem.extraModules = lib.mkOption {
            type = lib.types.listOf lib.types.deferredModule;
            default = [ ];
          };
          home-manager.sharedModules = lib.mkOption {
            type = lib.types.listOf lib.types.deferredModule;
            default = [ ];
          };
        };
        config.environment.systemPackages = [ fakeSkillPkg ];
      }
    ];
  };

  hjemViaNixosEval = lib.evalModules {
    specialArgs = { inherit pkgs; };
    modules = nixosForwardEval.config.hjem.extraModules ++ [
      hjemStub
      {
        config.agents = {
          autoCollectSkills = true;
          harnesses.claude.enable = true;
        };
      }
    ];
  };

  hmViaNixosEval = lib.evalModules {
    specialArgs = { inherit pkgs; };
    modules = nixosForwardEval.config.home-manager.sharedModules ++ [
      hmStub
      {
        config.agents = {
          autoCollectSkills = true;
          harnesses.claude.enable = true;
        };
      }
    ];
  };

  # Test Hjem autoCollectSkills + commandSkills + NixOS systemPackages forwarding.
  fakeCli = pkgs.writeShellScriptBin "fake-cli" ''
    printf '# Fake CLI\n'
  '';
  hjemCollectEval = lib.evalModules {
    specialArgs = { inherit pkgs; };
    modules = [
      hjemMod
      hjemStub
      {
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
{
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

  testHomeManagerDedupAutoDetectAndBuiltinSkill = {
    expr = {
      claudeEnabled = hmEval.config.agents.harnesses.claude.enable;
      rulesNotDuplicated = hmEval.config.home.file.".claude/CLAUDE.md".text == "# HM Rule\n";
      settingsProjected = hmEval.config.home.file ? ".claude/settings.json";
      builtinSkillInstalled = hmEval.config.home.file ? ".agents/skills/nix-agents";
      userPackagesForwarded = builtins.length hmEval.config.agents._userPackages == 1;
    };
    expected = {
      claudeEnabled = true;
      rulesNotDuplicated = true;
      settingsProjected = true;
      builtinSkillInstalled = true;
      userPackagesForwarded = true;
    };
  };

  testNixosWithoutHjemEvaluatesCleanly = {
    expr = nixosStandaloneEval.config;
    expected = { };
  };

  testNixosForwardsToHjemAndHomeManager = {
    expr = {
      hjemGotSystemPkg = hjemViaNixosEval.config.agents._systemPackages == [ fakeSkillPkg ];
      hjemMergedSkills = hjemViaNixosEval.config.files ? ".claude/skills";
      hmGotSystemPkg = hmViaNixosEval.config.agents._systemPackages == [ fakeSkillPkg ];
      hmMergedSkills = hmViaNixosEval.config.home.file ? ".claude/skills";
    };
    expected = {
      hjemGotSystemPkg = true;
      hjemMergedSkills = true;
      hmGotSystemPkg = true;
      hmMergedSkills = true;
    };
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
