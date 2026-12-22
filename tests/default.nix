# Aggregated evaluation test suite for nix-agents.
{
  lib,
  pkgs,
  agentsLib,
}:
let
  fixtures = import ./_fixtures.nix { inherit lib; };
  libTests = import ./lib.nix { inherit lib agentsLib fixtures; };
  moduleTests = import ./modules.nix {
    inherit
      lib
      pkgs
      agentsLib
      fixtures
      ;
  };
in
lib.runTests (libTests // moduleTests)
