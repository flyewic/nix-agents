---
name: nix-agents
description: Edit global AI agent rules, skills, slash commands, and MCP servers declaratively in Nix instead of mutating generated harness files in $HOME.
---

# Nix-Managed Agent Resources

Global steering rules, skills, slash commands, MCP servers, and harness settings on this machine are managed declaratively by `nix-agents` (NixOS / Hjem / Home Manager).

## Rules

1. **Do not hand-edit generated files in `$HOME`**:
   - Never edit `~/.claude/CLAUDE.md`, `~/.config/opencode/AGENTS.md`, `~/.gemini/config/GEMINI.md`, `~/.gemini/GEMINI.md`, `~/.codex/AGENTS.md`, `~/.cursor/rules/global.mdc`, `~/.codeium/windsurf/memories/global_rules.md`, `~/.pi/agent/AGENTS.md`, `~/.omp/agent/AGENTS.md`, `~/.kiro/steering/global.md`, `~/.config/amp/AGENTS.md`, or `~/.agents/skills/*` directly.
   - Any manual edits there will be overwritten on the next Nix rebuild or switch.
2. **Edit the Nix configuration instead**:
   - When asked to add, update, or remove a global skill, steering rule, slash command, MCP server, or harness setting, make the change in the user's Nix config (`agents.rules`, `agents.skills`, `agents.commands`, `agents.mcpServers`, or `agents.harnesses.<name>`).
   - If you add new files inside a flake repo, run `git add -N <path>` before evaluating or building.
   - Remind the user to switch/rebuild (or run their switch command if requested) so `nix-agents` projects the update across every enabled harness.
3. **Project-local files are still fine**:
   - Repo-local files inside a project workspace (like `./AGENTS.md`, `./.agents/skills/*`, or `./.claude/*`) are not managed by global `nix-agents` and can be edited normally.
