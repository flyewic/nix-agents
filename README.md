# nix-agents

Declarative, cross-harness AI agent resource manager for NixOS, Hjem, and Home Manager. Declare your global steering rules, skills, slash commands, and MCP servers once, and project them into whichever harnesses you have installed.

## Supported Harnesses

| Harness | Auto-detect packages | Rules | Skills | Commands | Settings / MCP |
| --- | --- | --- | --- | --- | --- |
| `claude` | `claude-code`, `claude` | `~/.claude/CLAUDE.md` | `~/.claude/skills/<name>` | `~/.claude/commands/<name>.md` | `~/.claude/settings.json`, `~/.claude/mcp.json` |
| `opencode` | `opencode`, `opencode-desktop` | `~/.config/opencode/AGENTS.md` | `~/.config/opencode/skills/<name>` | `~/.config/opencode/commands/<name>.md` | `~/.config/opencode/opencode.json` |
| `antigravity` | `antigravity`, `antigravity-cli`, `gemini-cli` | `~/.gemini/GEMINI.md` | `~/.gemini/config/skills/<name>` | - | `~/.gemini/settings.json` |
| `codex` | `codex`, `openai-codex` | `~/.codex/AGENTS.md` | `~/.codex/skills/<name>` | `~/.codex/prompts/<name>.md` | `~/.codex/config.toml` |
| `cursor` | `code-cursor`, `cursor` | `~/.cursor/AGENTS.md` | `~/.cursor/skills/<name>` | `~/.cursor/commands/<name>.md` | `~/.cursor/mcp.json` |

When any harness is enabled and `agents.sharedSkills = true` (default), skills are also linked into `~/.agents/skills/<name>`.

## Quick Start

Add the input to your `flake.nix`:

```nix
inputs.nix-agents.url = "github:flyewic/nix-agents";
```

### NixOS + Hjem (with auto-detection)

Import `inputs.nix-agents.nixosModules.default` on NixOS (auto-detects harnesses installed in `environment.systemPackages` and wires `hjemModules.default` for Hjem users), then declare your resources once:

```nix
{ inputs, ... }:
{
  imports = [ inputs.nix-agents.nixosModules.default ];

  hjem.users.alice.agents = {
    # Harnesses present in systemPackages enable automatically; override explicitly if needed:
    harnesses.claude.enable = true;

    rules = [
      ./agents/rules/global.md
      ./agents/rules/git.md
    ];

    skills = {
      worktrunk = ./agents/skills/worktrunk;
      herdr-core = "${inputs.herdr-core}/skills/herdr-core";
    };

    commands = {
      review = ./agents/commands/review.md;
    };

    mcpServers = {
      docs = {
        command = "npx";
        args = [ "-y" "@example/docs-mcp" ];
      };
    };

    # Per-harness overrides and settings (copied via `type = "copy"` in Hjem by default)
    harnesses.claude = {
      extraRules = [ ./agents/rules/claude-only.md ];
      settings.alwaysThinkingEnabled = true;
    };
  };
}
```

### Standalone Hjem / Home Manager

Import `inputs.nix-agents.hjemModules.default` or `inputs.nix-agents.homeManagerModules.default` directly in your user module.

## Design Notes

- **Never owns whole harness directories**: Only individual rules, settings, and skill subdirs are managed, leaving auth credentials (`.credentials.json`, `service.json`), histories, caches, and sessions untouched.
- **Mutable settings**: `mutableSettings = true` (default) uses `type = "copy"` in Hjem so harnesses can still persist UI changes without failing on read-only Nix store symlinks.
- **Pairs with `nix-splice`**: Pass `config.splice.renderFile ./rules/global.md` into `agents.rules` if you want per-host `@nixos:` conditionals inside your steering docs.

## Running Tests

```bash
nix flake check
```

## License

MIT
