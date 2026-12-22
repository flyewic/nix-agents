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
          tests = import ./tests { inherit lib pkgs agentsLib; };
        in
        {
          tests =
            if tests == [ ] then
              pkgs.runCommand "nix-agents-tests" { } "touch $out"
            else
              throw "nix-agents test failures:\n${lib.generators.toPretty { } tests}";

          skill-collection = import ./tests/skill-collection.nix { inherit pkgs agentsLib; };

          formatting = pkgs.runCommand "nix-agents-formatting" { nativeBuildInputs = [ pkgs.nixfmt ]; } ''
            find ${self} -name '*.nix' -print0 | xargs -0 nixfmt --check
            touch $out
          '';

          statix = pkgs.runCommand "nix-agents-statix" { nativeBuildInputs = [ pkgs.statix ]; } ''
            statix check ${self}
            touch $out
          '';

          deadnix = pkgs.runCommand "nix-agents-deadnix" { nativeBuildInputs = [ pkgs.deadnix ]; } ''
            deadnix --fail ${self}
            touch $out
          '';
        }
      );

      devShells = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShellNoCC {
            packages = [
              pkgs.nixfmt-tree
              pkgs.statix
              pkgs.deadnix
            ];
          };
        }
      );

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}
