# Home Manager module for nix-agents.
{ agentsLib }:
{ config, lib, ... }:
let
  cfg = config.agents;

  toHmFile =
    spec:
    (lib.optionalAttrs (spec ? text) { inherit (spec) text; })
    // (lib.optionalAttrs (spec ? source) { inherit (spec) source; });

  detected =
    if cfg.autoDetect && (config ? home) && (config.home ? packages) then
      agentsLib.detectEnabledHarnesses config.home.packages
    else
      { };
in
{
  imports = [ (import ./shared.nix { inherit agentsLib; }) ];

  config = lib.mkIf cfg.enable {
    agents.harnesses = lib.mapAttrs (_: isPresent: { enable = lib.mkDefault isPresent; }) (
      lib.filterAttrs (_: v: v) detected
    );

    home.file = lib.mapAttrs (_: toHmFile) cfg.plan.homeFiles;
    xdg.configFile = lib.mapAttrs (_: toHmFile) cfg.plan.xdgConfigFiles;
  };
}
