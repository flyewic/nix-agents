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
    if (config ? home) && (config.home ? packages) then
      agentsLib.detectEnabledHarnesses config.home.packages
    else
      { };
in
{
  key = "nix-agents-home-manager";
  imports = [ (import ./shared.nix { inherit agentsLib; }) ];

  config = lib.mkIf cfg.enable {
    # Static harness keys prevent eager evaluation of `home.packages` during merge.
    agents.harnesses = lib.genAttrs (builtins.attrNames agentsLib.harnesses) (name: {
      enable = lib.mkIf (cfg.autoDetect && (detected.${name} or false)) (lib.mkDefault true);
    });

    agents._userPackages = lib.optionals (
      (config ? home) && (config.home ? packages)
    ) config.home.packages;

    home.file = lib.mapAttrs (_: toHmFile) cfg.plan.homeFiles;
    xdg.configFile = lib.mapAttrs (_: toHmFile) cfg.plan.xdgConfigFiles;
  };
}
