# MCP server validation and per-harness schema converters.
{ lib }:
let
  # Validate that an MCP server defines either `command` or `url`.
  assertValidMcp =
    name: srv:
    let
      hasCmd = (srv.command or null) != null;
      hasUrl = (srv.url or null) != null;
    in
    if !hasCmd && !hasUrl then
      throw "nix-agents: MCP server '${name}' must set either 'command' or 'url'"
    else
      srv;

  # Standard MCP JSON shape (Antigravity, Cursor, Windsurf, Kiro, Amp).
  toStandardMcp =
    name: rawSrv:
    let
      srv = assertValidMcp name rawSrv;
    in
    if (srv.url or null) != null then
      {
        type = srv.type or "http";
        inherit (srv) url;
      }
      // lib.optionalAttrs ((srv.headers or { }) != { }) { inherit (srv) headers; }
      // lib.optionalAttrs (srv.disabled or false) { disabled = true; }
    else
      {
        inherit (srv) command;
      }
      // lib.optionalAttrs ((srv.args or [ ]) != [ ]) { inherit (srv) args; }
      // lib.optionalAttrs ((srv.env or { }) != { }) { inherit (srv) env; }
      // lib.optionalAttrs (srv.disabled or false) { disabled = true; };

  # Gemini CLI `settings.json` MCP shape (`httpUrl` for streamable HTTP).
  toGeminiMcp =
    name: rawSrv:
    let
      srv = assertValidMcp name rawSrv;
    in
    if (srv.url or null) != null then
      {
        httpUrl = srv.url;
      }
      // lib.optionalAttrs ((srv.headers or { }) != { }) { inherit (srv) headers; }
    else
      {
        inherit (srv) command;
      }
      // lib.optionalAttrs ((srv.args or [ ]) != [ ]) { inherit (srv) args; }
      // lib.optionalAttrs ((srv.env or { }) != { }) { inherit (srv) env; };

  # OpenCode 2.x MCP schema (`opencode.json` -> `mcp.servers.<name>`).
  toOpenCodeMcp =
    name: rawSrv:
    let
      srv = assertValidMcp name rawSrv;
    in
    if (srv.url or null) != null then
      {
        type = "remote";
        inherit (srv) url;
      }
      // lib.optionalAttrs ((srv.headers or { }) != { }) { inherit (srv) headers; }
      // lib.optionalAttrs (srv.disabled or false) { disabled = true; }
    else
      {
        type = "local";
        command = [ srv.command ] ++ (srv.args or [ ]);
      }
      // lib.optionalAttrs ((srv.env or { }) != { }) { environment = srv.env; }
      // lib.optionalAttrs (srv.disabled or false) { disabled = true; };

  # Codex / Grok TOML MCP schema (`mcp_servers.<name>`).
  toCodexMcp =
    name: rawSrv:
    let
      srv = assertValidMcp name rawSrv;
    in
    if (srv.url or null) != null then
      {
        inherit (srv) url;
      }
      // lib.optionalAttrs ((srv.headers or { }) != { }) { http_headers = srv.headers; }
      // lib.optionalAttrs (srv.disabled or false) { enabled = false; }
    else
      {
        inherit (srv) command;
      }
      // lib.optionalAttrs ((srv.args or [ ]) != [ ]) { inherit (srv) args; }
      // lib.optionalAttrs ((srv.env or { }) != { }) { inherit (srv) env; }
      // lib.optionalAttrs (srv.disabled or false) { enabled = false; };
in
{
  inherit
    assertValidMcp
    toStandardMcp
    toGeminiMcp
    toOpenCodeMcp
    toCodexMcp
    ;
}
