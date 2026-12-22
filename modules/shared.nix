# Shared `agents.*` options for Hjem, Home Manager, and NixOS.
{ agentsLib }:
args@{
  config,
  lib,
  ...
}:
let
  pkgs = args.pkgs or null;
  cfg = config.agents;

  resourceSourceType = lib.types.either lib.types.path (
    lib.types.either lib.types.package lib.types.str
  );

  commandSkillType = lib.types.submodule {
    options = {
      package = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = null;
        description = "Package providing the executable to invoke (via `lib.getExe`).";
      };
      args = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ "--skill" ];
        description = "Arguments passed to `package`'s executable.";
      };
      command = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Custom shell command printing `SKILL.md` to stdout (overrides `package`/`args`).";
      };
      description = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Optional YAML frontmatter description prepended when stdout does not already start with `---`.";
      };
    };
  };

  mcpServerType = lib.types.submodule {
    options = {
      command = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Executable for a local stdio MCP server.";
      };
      args = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Arguments passed to `command`.";
      };
      env = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        description = "Environment variables passed to the MCP server.";
      };
      url = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Endpoint URL for a remote HTTP/SSE MCP server.";
      };
      headers = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        description = "HTTP headers for a remote MCP server.";
      };
      disabled = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Keep the server declared but disabled.";
      };
    };
  };

  mkHarnessOptions =
    name:
    lib.mkOption {
      default = { };
      description = "Configuration for the ${name} agent harness.";
      type = lib.types.submodule {
        options = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Project declared agent resources into ${name}.";
          };
          extraRules = lib.mkOption {
            type = lib.types.listOf lib.types.anything;
            default = [ ];
            description = "Additional steering/rule files appended only for ${name}.";
          };
          extraSkills = lib.mkOption {
            type = lib.types.attrsOf resourceSourceType;
            default = { };
            description = "Additional skill directories linked only for ${name}.";
          };
          extraSkillPackages = lib.mkOption {
            type = lib.types.listOf lib.types.package;
            default = [ ];
            description = "Additional packages scanned for `SKILL.md` directories only for ${name}.";
          };
          extraCommands = lib.mkOption {
            type = lib.types.attrsOf resourceSourceType;
            default = { };
            description = "Additional slash commands/prompts only for ${name}.";
          };
          extraMcpServers = lib.mkOption {
            type = lib.types.attrsOf mcpServerType;
            default = { };
            description = "Additional or overriding MCP servers for ${name}.";
          };
          settings = lib.mkOption {
            type = lib.types.attrsOf lib.types.anything;
            default = { };
            description = "Harness-specific settings merged into ${name}'s config file.";
          };
          mutableSettings = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Copy mutable settings files instead of symlinking in Hjem (`type = \"copy\"`). Ignored by Home Manager.";
          };
        };
      };
    };

  generatedCommandSkills =
    if cfg.commandSkills == { } then
      { }
    else if pkgs == null then
      throw "nix-agents: `agents.commandSkills` requires `pkgs` to be available in module arguments"
    else
      lib.mapAttrs (
        name: spec:
        agentsLib.mkCommandSkill pkgs {
          inherit name;
          inherit (spec)
            package
            args
            command
            description
            ;
        }
      ) cfg.commandSkills;

  effectiveSkills =
    (lib.optionalAttrs cfg.builtinSkills.nixAgents.enable {
      inherit (agentsLib.builtinSkills) nix-agents;
    })
    // generatedCommandSkills
    // cfg.skills;

  effectiveSkillPackages =
    (lib.optionals cfg.autoCollectSkills (cfg._systemPackages ++ cfg._userPackages))
    ++ cfg.skillPackages;

  plan =
    if cfg.enable then
      agentsLib.mkPlan {
        inherit pkgs;
        inherit (cfg)
          rules
          commands
          mcpServers
          sharedSkills
          ;
        skills = effectiveSkills;
        skillPackages = effectiveSkillPackages;
        harnessConfigs = cfg.harnesses;
      }
    else
      {
        homeFiles = { };
        xdgConfigFiles = { };
      };
in
{
  key = "nix-agents-shared";

  options.agents = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable nix-agents resource projection.";
    };

    autoDetect = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Auto-enable harnesses whose packages are present in user packages (explicit `harnesses.<name>.enable` always wins).";
    };

    autoCollectSkills = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Automatically scan installed system and user packages at build time for `share/skills/**/SKILL.md` and `share/*/skills/*/SKILL.md` directories (zero IFD).";
    };

    sharedSkills = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Also link shared skills into `~/.agents/skills` when any harness is enabled.";
    };

    builtinSkills.nixAgents.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Install the built-in `nix-agents` skill reminding agents to edit your Nix config instead of mutating generated harness files in `$HOME`.";
    };

    rules = lib.mkOption {
      type = lib.types.listOf lib.types.anything;
      default = [ ];
      description = "Global steering/instruction files (paths, derivations, strings, or `{ path | text }`) concatenated into each enabled harness's rules file.";
    };

    skills = lib.mkOption {
      type = lib.types.attrsOf resourceSourceType;
      default = { };
      description = "Named skill directories (each containing `SKILL.md`) projected into every enabled harness.";
    };

    skillPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = "Packages scanned at build time for `share/skills/**/SKILL.md` and `share/*/skills/*/SKILL.md` directories, merged with `agents.skills` (explicit `agents.skills` wins on name conflicts).";
    };

    commandSkills = lib.mkOption {
      type = lib.types.attrsOf commandSkillType;
      default = { };
      description = "Skills generated at build time by running a CLI command (e.g. `tool --skill`) into `SKILL.md`.";
    };

    commands = lib.mkOption {
      type = lib.types.attrsOf resourceSourceType;
      default = { };
      description = "Named slash commands/prompts (paths, derivations, or markdown strings) projected into harnesses that support them.";
    };

    mcpServers = lib.mkOption {
      type = lib.types.attrsOf mcpServerType;
      default = { };
      description = "Global MCP server definitions projected into every enabled harness that supports declarative MCP config.";
    };

    harnesses = lib.genAttrs (builtins.attrNames agentsLib.harnesses) mkHarnessOptions;

    _systemPackages = lib.mkOption {
      type = lib.types.listOf lib.types.anything;
      default = [ ];
      internal = true;
      description = "Internal: NixOS `environment.systemPackages` forwarded by `nixosModules.default` for `autoCollectSkills`.";
    };

    _userPackages = lib.mkOption {
      type = lib.types.listOf lib.types.anything;
      default = [ ];
      internal = true;
      description = "Internal: Hjem `packages` or Home Manager `home.packages` forwarded for `autoCollectSkills`.";
    };

    plan = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      readOnly = true;
      internal = true;
      default = plan;
      description = "Computed `{ homeFiles; xdgConfigFiles; }` projection plan.";
    };
  };
}
