# Public library facade for nix-agents.
{ lib }:
let
  harnesses = import ./harnesses.nix { inherit lib; };

  builtinSkills = {
    nix-agents = ../skills/nix-agents;
  };

  skills = import ./skills.nix {
    inherit lib;
    inherit (plan) validateName;
  };

  plan = import ./plan.nix {
    inherit lib harnesses;
    inherit (skills) collectSkillsDir;
  };
in
{
  inherit harnesses builtinSkills;
  inherit (skills) mkCommandSkill collectSkillsDir;
  inherit (plan) renderRules mkPlan detectEnabledHarnesses;
}
