# NixOS module for nix-agents: auto-detects harnesses installed in
# `environment.systemPackages` and forwards defaults to Hjem users when Hjem is enabled.
{ agentsLib }:
{ config, lib, ... }:
let
  detected = agentsLib.detectEnabledHarnesses config.environment.systemPackages;
in
{
  config = lib.mkIf (config ? hjem) {
    hjem.extraModules = [
      (import ./hjem.nix { inherit agentsLib; })
      (
        { config, ... }:
        {
          agents.harnesses = lib.mkIf config.agents.autoDetect (
            lib.mapAttrs (_: isPresent: { enable = lib.mkDefault isPresent; }) (
              lib.filterAttrs (_: v: v) detected
            )
          );
        }
      )
    ];
  };
}
