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

          # Real build-time verification of `collectSkillsDir` and `mkCommandSkill`.
          fakePkgNested = pkgs.runCommand "fake-pkg-nested" { } ''
            mkdir -p $out/share/skills/worktrunk/worktrunk $out/share/skills/worktrunk/wt-switch-create
            printf '# worktrunk\n' > $out/share/skills/worktrunk/worktrunk/SKILL.md
            printf '# wt-switch-create\n' > $out/share/skills/worktrunk/wt-switch-create/SKILL.md
          '';
          fakePkgFlat = pkgs.runCommand "fake-pkg-flat" { } ''
            mkdir -p $out/share/skills/flat-skill
            printf '# flat\n' > $out/share/skills/flat-skill/SKILL.md
          '';
          fakePkgCustom = pkgs.runCommand "fake-pkg-custom" { } ''
            mkdir -p $out/share/klang/skills/klang
            printf '# klang\n' > $out/share/klang/skills/klang/SKILL.md
          '';
          fakePkgOverride = pkgs.runCommand "fake-override-skill" { } ''
            mkdir -p $out
            printf '# overridden\n' > $out/SKILL.md
          '';
          fakeToolNoFm = pkgs.writeShellScriptBin "fake-tool" ''
            printf '# Fake Tool\nUsage info.\n'
          '';
          fakeToolWithFm = pkgs.writeShellScriptBin "fake-tool-fm" ''
            printf -- '---\nname: already\ndescription: Already has frontmatter\n---\n\n# Body\n'
          '';
          cmdSkillPrepended = agentsLib.mkCommandSkill pkgs {
            name = "fake-tool";
            package = fakeToolNoFm;
            description = "Generated description";
          };
          cmdSkillKept = agentsLib.mkCommandSkill pkgs {
            name = "already";
            package = fakeToolWithFm;
            description = "Should not duplicate";
          };
          collectedDir = agentsLib.collectSkillsDir pkgs {
            packages = [
              fakePkgNested
              fakePkgFlat
              fakePkgCustom
            ];
            skills = {
              klang = fakePkgOverride;
              fake-tool = cmdSkillPrepended;
              already = cmdSkillKept;
            };
          };
        in
        {
          tests =
            if tests == [ ] then
              pkgs.runCommand "nix-agents-tests" { } "touch $out"
            else
              throw "nix-agents test failures:\n${lib.generators.toPretty { } tests}";

          skill-collection = pkgs.runCommand "nix-agents-skill-collection-check" { } ''
            test -f ${collectedDir}/worktrunk/SKILL.md
            test -f ${collectedDir}/wt-switch-create/SKILL.md
            test -f ${collectedDir}/flat-skill/SKILL.md
            grep -qx '# overridden' ${collectedDir}/klang/SKILL.md
            grep -qx 'description: Generated description' ${collectedDir}/fake-tool/SKILL.md
            grep -qx '# Fake Tool' ${collectedDir}/fake-tool/SKILL.md
            grep -qx 'description: Already has frontmatter' ${collectedDir}/already/SKILL.md
            ! grep -q 'Should not duplicate' ${collectedDir}/already/SKILL.md
            touch $out
          '';
        }
      );

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}
