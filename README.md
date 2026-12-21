# nix-agents

Declarative, cross-harness AI agent resource manager for NixOS, Hjem, and Home Manager. Declare your global steering rules, skills, slash commands, and MCP servers once, and project them into whichever harnesses you have installed.

## Supported Harnesses (12)

| Harness | Auto-detect packages | Rules | Skills | Commands | Settings / MCP |
| --- | --- | --- | --- | --- | --- |
| `claude` | `claude-code`, `claude` | `~/.claude/CLAUDE.md` | `~/.claude/skills/<name>` | `~/.claude/commands/<name>.md` | `~/.claude/settings.json` (MCP stays in mutable `~/.claude.json`) |
| `opencode` | `opencode`, `opencode-desktop` | `~/.config/opencode/AGENTS.md` | `~/.config/opencode/skills/<name>` | `~/.config/opencode/commands/<name>.md` | `~/.config/opencode/opencode.json` (2.x `mcp.servers.*`) |
| `antigravity` | `antigravity-ide`, `antigravity-cli`, `antigravity` | `~/.gemini/config/GEMINI.md` | `~/.gemini/config/skills/<name>` | - | `~/.gemini/antigravity-cli/settings.json`, `~/.gemini/config/mcp_config.json` |
| `gemini` | `gemini-cli`, `gemini-cli-bin` | `~/.gemini/GEMINI.md` | `~/.gemini/skills/<name>` | `~/.gemini/commands/<name>.md` | `~/.gemini/settings.json` (`mcpServers` + `mcp.excluded`) |
| `codex` | `codex`, `openai-codex` | `~/.codex/AGENTS.md` | `~/.codex/skills/<name>` | - | `~/.codex/config.toml` (`[mcp_servers.*]`) |
| `cursor` | `cursor`, `code-cursor` | `~/.cursor/rules/global.mdc` | `~/.cursor/skills/<name>` | `~/.cursor/commands/<name>.md` | `~/.cursor/mcp.json` |
| `windsurf` | `windsurf` | `~/.codeium/windsurf/memories/global_rules.md` | `~/.codeium/windsurf/skills/<name>` | - | `~/.codeium/windsurf/mcp_config.json` |
| `pi` | `pi`, `pi-coding-agent` | `~/.pi/agent/AGENTS.md` | `~/.pi/agent/skills/<name>` | `~/.pi/agent/prompts/<name>.md` | `~/.pi/agent/settings.json` |
| `omp` | `omp`, `oh-my-pi` | `~/.omp/agent/AGENTS.md` | `~/.omp/agent/skills/<name>` | `~/.omp/agent/prompts/<name>.md` | `~/.omp/agent/config.yml` |
| `grok` | `grok`, `grok-cli` | `~/.grok/AGENTS.md` | `~/.grok/skills/<name>` | - | `~/.grok/config.toml` (`[mcp_servers.*]`) |
| `kiro` | `kiro`, `kiro-cli` | `~/.kiro/steering/global.md` | `~/.kiro/skills/<name>` | - | `~/.kiro/settings/mcp.json` |
| `amp` | `amp`, `amp-cli` | `~/.config/amp/AGENTS.md` | `~/.config/amp/skills/<name>` | - | `~/.config/amp/settings.json` (`amp.mcpServers`) |

When any harness is enabled and `agents.sharedSkills = true` (default), skills are also linked into `~/.agents/skills/<name>`.

## Automatic Skill Discovery & Command Skills

- **`agents.autoCollectSkills = true`** scans your installed system packages (`environment.systemPackages`, forwarded automatically by `nixosModules.default`) and user packages (`packages` / `home.packages`) at build time (zero IFD) for standard skill directories:
  - `$pkg/share/skills/<pkg>/<skill>/SKILL.md` (nixpkgs `installAgentSkills`, e.g. `herdr-core`, `worktrunk`)
  - `$pkg/share/skills/<skill>/SKILL.md`
  - `$pkg/share/<pkg>/skills/<skill>/SKILL.md`
- **`agents.skillPackages = [ ... ]`** scans an explicit list of packages without turning on global scanning.
- **`agents.commandSkills.<name>`** generates a skill at build time from a CLI flag (defaults to `<exe> --skill`) and prepends YAML frontmatter when `description` is set and stdout does not already start with `---`.
- Explicit `agents.skills.<name>` entries always win on name conflicts.

## Built-in Self-Steering Skill

Turn on `agents.builtinSkills.nixAgents.enable = true` to ship a `nix-agents` skill into every enabled harness. It tells agents not to hand-edit generated files in `$HOME` (`~/.claude/CLAUDE.md`, `~/.agents/skills/*`, `~/.config/opencode/*`, etc.) and to update your Nix config instead.

## Quick Start

Add the input to your `flake.nix`:

```nix
inputs.nix-agents.url = "github:flyewic/nix-agents";
```

### NixOS + Hjem

```nix
{ inputs, ... }:
{
  imports = [ inputs.nix-agents.nixosModules.default ];

  hjem.users.alice.agents = {
    builtinSkills.nixAgents.enable = true;

    harnesses = {
      claude.enable = true;
      opencode.enable = true;
      antigravity.enable = true;
    };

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

    # Per-harness overrides and settings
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

- **Never owns whole harness directories**: Only individual rules, settings, and skill subdirs are managed, leaving auth credentials (`.credentials.json`, `.claude.json`, `service.json`), histories, caches, and sessions untouched.
- **Mutable settings**: `harnesses.<name>.mutableSettings = true` (default) uses `type = "copy"` in Hjem so harnesses can persist UI changes without failing on read-only Nix store symlinks. In Home Manager, `mutableSettings` is ignored and files remain store symlinks.
- **OpenCode `opencode.json` vs `opencode.jsonc`**: OpenCode generates `opencode.jsonc` on first run; remove any leftover `opencode.jsonc` when switching to declarative `opencode.json`.
- **Pairs with `nix-splice`**: Pass `config.splice.renderFile ./rules/global.md` into `agents.rules` if you want per-host `@nixos:` conditionals inside your steering docs.

## Running Tests

```bash
nix flake check
```

## License

MIT
