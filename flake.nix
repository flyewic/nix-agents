{
  description = "Declarative, cross-harness AI agent resource manager for NixOS, Hjem, and Home Manager";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      agentsLib = import ./lib { inherit lib; };

      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAllSystems = lib.genAttrs systems;
    in
    {
      lib = agentsLib;

      hjemModules.default = import ./modules/hjem.nix { inherit agentsLib; };
      homeManagerModules.default = import ./modules/home-manager.nix { inherit agentsLib; };
      nixosModules.default = import ./modules/nixos.nix { inherit agentsLib; };

      checks = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          tests = import ./tests { inherit lib agentsLib; };
        in
        {
          tests =
            if tests == [ ] then
              pkgs.runCommand "nix-agents-tests" { } "touch $out"
            else
              throw "nix-agents test failures:\n${lib.generators.toPretty { } tests}";
        }
      );

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}
