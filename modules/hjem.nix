# Hjem module for nix-agents.
{ agentsLib }:
{ config, lib, ... }:
let
  cfg = config.agents;

  toHjemFile =
    spec:
    (lib.optionalAttrs (spec ? text) { inherit (spec) text; })
    // (lib.optionalAttrs (spec ? source) { inherit (spec) source; })
    // (lib.optionalAttrs (spec.mutable or false) { type = "copy"; });

  detected =
    if cfg.autoDetect && (config ? packages) then
      agentsLib.detectEnabledHarnesses config.packages
    else
      { };
in
{
  imports = [ (import ./shared.nix { inherit agentsLib; }) ];

  config = lib.mkIf cfg.enable {
    agents.harnesses = lib.mapAttrs (_: isPresent: { enable = lib.mkDefault isPresent; }) (
      lib.filterAttrs (_: v: v) detected
    );

    files = lib.mapAttrs (_: toHjemFile) cfg.plan.homeFiles;
    xdg.config.files = lib.mapAttrs (_: toHjemFile) cfg.plan.xdgConfigFiles;
  };
}
