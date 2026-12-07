{
  config,
  lib,
  pkgs,
  ...
}:
let
  agentsLib = import ../lib { inherit lib; };

  cfg = config.programs.agents;

  location = lib.types.path;
  locationDescription = "A path in the Nix store (a path inside a flake or a flake input) is linked from the store. Any other absolute path is linked live, so edits apply without a rebuild.";

  enabledProviders = lib.filterAttrs (_: provider: provider.enable) cfg.providers;

  storeInputs = lib.filterAttrs (_: input: agentsLib.isStorePath input.path) cfg.skills.inputs;
  liveInputs = lib.filterAttrs (_: input: !(agentsLib.isStorePath input.path)) cfg.skills.inputs;

  storeSkills = agentsLib.select { inherit ((agentsLib.discoverSources storeInputs)) catalog; };

  linkConfig = pkgs.writeText "agents-links.json" (
    builtins.toJSON {
      skillTargets = lib.unique (lib.mapAttrsToList (_: provider: provider.skillsTarget) enabledProviders);

      instructions = lib.mapAttrsToList (_: provider: {
        target = provider.instructionsTarget;
        source = toString provider.instructions;
      }) (lib.filterAttrs (_: provider: provider.instructions != null) enabledProviders);

      storeSkills = lib.mapAttrsToList (id: entry: {
        inherit id;
        inherit (entry) input path;
      }) storeSkills;

      liveInputs = lib.mapAttrsToList (name: input: {
        inherit name;
        inherit (input) flatten maxDepth allow exclude;
        root = agentsLib.inputRoot input;
      }) liveInputs;
    }
  );

  linkScript = pkgs.writeShellApplication {
    name = "link-agents";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      gawk
      gnused
      jq
    ];
    text = builtins.readFile ../scripts/link-agents.sh;
  };

  mkProvider =
    name:
    { instructionsTarget, skillsTarget }:
    lib.mkOption {
      default = { };
      description = "${name} settings.";
      type = lib.types.submodule {
        options = {
          enable = lib.mkEnableOption name;
          instructions = lib.mkOption {
            type = lib.types.nullOr location;
            default = cfg.instructions;
            defaultText = lib.literalExpression "config.programs.agents.instructions";
            description = "Instructions file for ${name}. ${locationDescription}";
          };
          instructionsTarget = lib.mkOption {
            type = lib.types.str;
            default = instructionsTarget;
            description = "Where ${name} reads its global instructions, relative to the user's home unless absolute.";
          };
          skillsTarget = lib.mkOption {
            type = lib.types.str;
            default = skillsTarget;
            description = "Directory ${name} reads skills from, relative to the user's home unless absolute.";
          };
        };
      };
    };
in
{
  options.programs.agents = {
    enable = lib.mkEnableOption "declarative coding agent configuration";

    user = lib.mkOption {
      type = lib.types.str;
      description = "User whose home gets the links.";
    };

    linkCommand = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      internal = true;
      default = "${lib.getExe linkScript} ${linkConfig}";
      description = "Command that makes the links. Run it as the user.";
    };

    providers = {
      claude = mkProvider "Claude Code" {
        instructionsTarget = ".claude/CLAUDE.md";
        skillsTarget = ".claude/skills";
      };
      codex = mkProvider "Codex" {
        instructionsTarget = ".codex/AGENTS.md";
        skillsTarget = ".agents/skills";
      };
      opencode = mkProvider "OpenCode" {
        instructionsTarget = ".config/opencode/AGENTS.md";
        skillsTarget = ".agents/skills";
      };
    };

    instructions = lib.mkOption {
      type = lib.types.nullOr location;
      default = null;
      description = "Instructions file shared by every enabled provider. ${locationDescription}";
    };

    skills.inputs = lib.mkOption {
      default = { };
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            path = lib.mkOption {
              type = location;
              description = "Skill root. A store path is scanned at evaluation. Any other absolute path is scanned at activation and linked live.";
            };
            subdir = lib.mkOption {
              type = lib.types.str;
              default = "";
              description = "Subdirectory of path to scan.";
            };
            allow = lib.mkOption {
              type = lib.types.nullOr (lib.types.either lib.types.bool (lib.types.listOf lib.types.str));
              default = null;
              description = "Which skills to take from this input: null or true for all, false for none, or a list of skill ids.";
            };
            exclude = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Skill ids to leave out of this input.";
            };
            flatten = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Use each skill directory's basename as its id instead of its path relative to the root.";
            };
            maxDepth = lib.mkOption {
              type = lib.types.int;
              default = 6;
              description = "Maximum directory depth to scan below the root.";
            };
          };
        }
      );
    };
  };
}
