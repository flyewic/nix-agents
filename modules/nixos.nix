# NixOS module for nix-agents: injects the Hjem module into `hjem.extraModules`
# when Hjem is loaded on the host. Safe to import even when Hjem is absent.
{ agentsLib }:
{
  lib,
  options,
  ...
}:
{
  key = "nix-agents-nixos";

  config = lib.optionalAttrs (options ? hjem) {
    hjem.extraModules = [ (import ./hjem.nix { inherit agentsLib; }) ];
  };
}
