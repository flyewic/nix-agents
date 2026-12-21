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

  detected = if config ? packages then agentsLib.detectEnabledHarnesses config.packages else { };
in
{
  key = "nix-agents-hjem";
  imports = [ (import ./shared.nix { inherit agentsLib; }) ];

  config = lib.mkIf cfg.enable {
    # Static harness keys prevent eager evaluation of `config.packages` during merge.
    agents.harnesses = lib.genAttrs (builtins.attrNames agentsLib.harnesses) (name: {
      enable = lib.mkIf (cfg.autoDetect && (detected.${name} or false)) (lib.mkDefault true);
    });

    agents._userPackages = lib.optionals (config ? packages) config.packages;

    files = lib.mapAttrs (_: toHjemFile) cfg.plan.homeFiles;
    xdg.config.files = lib.mapAttrs (_: toHjemFile) cfg.plan.xdgConfigFiles;
  };
}
