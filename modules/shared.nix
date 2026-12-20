# Shared `agents.*` options for Hjem, Home Manager, and NixOS.
{ agentsLib }:
{ config, lib, ... }:
let
  cfg = config.agents;

  skillPathType = lib.types.either lib.types.path (lib.types.either lib.types.package lib.types.str);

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
            type = lib.types.attrsOf skillPathType;
            default = { };
            description = "Additional skill directories linked only for ${name}.";
          };
          extraCommands = lib.mkOption {
            type = lib.types.attrsOf skillPathType;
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

  effectiveSkills =
    (lib.optionalAttrs cfg.builtinSkills.nixAgents.enable {
      nix-agents = agentsLib.builtinSkills.nix-agents;
    })
    // cfg.skills;

  plan =
    if cfg.enable then
      agentsLib.mkPlan {
        inherit (cfg)
          rules
          commands
          mcpServers
          sharedSkills
          ;
        skills = effectiveSkills;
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

    sharedSkills = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Also link shared skills into `~/.agents/skills/<name>` when any harness is enabled.";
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
      type = lib.types.attrsOf skillPathType;
      default = { };
      description = "Named skill directories (each containing `SKILL.md`) projected into every enabled harness.";
    };

    commands = lib.mkOption {
      type = lib.types.attrsOf skillPathType;
      default = { };
      description = "Named slash commands/prompts (paths, derivations, or markdown strings) projected into harnesses that support them.";
    };

    mcpServers = lib.mkOption {
      type = lib.types.attrsOf mcpServerType;
      default = { };
      description = "Declarative MCP server definitions projected into each enabled harness's native schema.";
    };

    harnesses = lib.mapAttrs (name: _: mkHarnessOptions name) agentsLib.harnesses;

    plan = lib.mkOption {
      type = lib.types.raw;
      readOnly = true;
      description = "Computed `{ homeFiles; xdgConfigFiles; }` projection plan.";
    };
  };

  config.agents.plan = plan;
}
