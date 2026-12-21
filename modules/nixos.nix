# NixOS module for nix-agents: injects the Hjem and/or Home Manager modules
# when loaded on the host and forwards `environment.systemPackages` for
# `agents.autoCollectSkills`. Safe to import even when neither is present.
{ agentsLib }:
{
  config,
  lib,
  options,
  ...
}:
let
  systemPackages =
    if options ? environment && options.environment ? systemPackages then
      config.environment.systemPackages
    else
      [ ];

  forwardSystemPackages = {
    agents._systemPackages = systemPackages;
  };
in
{
  key = "nix-agents-nixos";

  config = lib.mkMerge [
    (lib.optionalAttrs (options ? hjem) {
      hjem.extraModules = [
        (import ./hjem.nix { inherit agentsLib; })
        forwardSystemPackages
      ];
    })
    (lib.optionalAttrs (options ? home-manager && options.home-manager ? sharedModules) {
      home-manager.sharedModules = [
        (import ./home-manager.nix { inherit agentsLib; })
        forwardSystemPackages
      ];
    })
  ];
}
