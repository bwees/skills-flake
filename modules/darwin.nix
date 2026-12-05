{
  config,
  lib,
  pkgs,
  ...
}:
let
  skillsLib = import ../lib { inherit lib; };

  cfg = config.programs.agent-skills;
  user = config.system.primaryUser;
  home = config.users.users.${user}.home;

  discovered = skillsLib.discoverSources cfg.inputs;
  selected = skillsLib.select {
    inherit (discovered) catalog;
    inputNames = lib.attrNames cfg.inputs;
    inherit (cfg) allow exclude;
  };
  materialized = skillsLib.materialize selected;

  linkPath = target: if lib.hasPrefix "/" target then target else "${home}/${target}";

  links = lib.mapAttrs' (
    target: source: lib.nameValuePair (linkPath target) source
  ) (skillsLib.mkLinks { selected = materialized; targets = cfg.targets; });

  manifest = pkgs.writeText "agent-skills-links" (
    lib.concatStrings (lib.mapAttrsToList (target: source: "${target}\t${source}\n") links)
  );

  linkScript = pkgs.writeShellScript "link-agent-skills" ''
    set -euo pipefail

    state="$HOME/.local/state/agent-skills/links"
    mkdir -p "$(dirname "$state")"

    if [ -f "$state" ]; then
      while IFS=$'\t' read -r target source; do
        still_linked=$(awk -F'\t' -v t="$target" '$1 == t' ${manifest})
        if [ -z "$still_linked" ] && [ "$(readlink "$target" || true)" = "$source" ]; then
          echo "removing stale skill link $target"
          rm -f "$target"
        fi
      done < "$state"
    fi

    while IFS=$'\t' read -r target source; do
      mkdir -p "$(dirname "$target")"
      if [ -e "$target" ] && [ ! -L "$target" ]; then
        echo "removing conflicting $target"
        rm -rf "$target"
      fi
      ln -sfn "$source" "$target"
    done < ${manifest}

    install -m 644 ${manifest} "$state"
  '';
in
{
  options.programs.agent-skills = {
    enable = lib.mkEnableOption "declarative agent skills";

    inputs = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            path = lib.mkOption {
              type = lib.types.path;
              description = "Skill root Nix can read at evaluation time: a path inside this flake or a store path such as a flake input.";
            };
            link = lib.mkOption {
              type = lib.types.nullOr (lib.types.either lib.types.path lib.types.str);
              default = null;
              description = "Optional live root to link to instead of path. Use for a local checkout so edits apply without a rebuild.";
            };
            subdir = lib.mkOption {
              type = lib.types.str;
              default = "";
              description = "Subdirectory of path to scan.";
            };
            mode = lib.mkOption {
              type = lib.types.enum [
                "symlink"
                "store"
              ];
              default = "symlink";
              description = "symlink links each skill to its live location; store copies it into the Nix store first.";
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
      default = { };
    };

    allow = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.attrsOf (lib.types.either lib.types.bool (lib.types.listOf lib.types.str))
      );
      default = null;
      description = ''
        Allowlist keyed by input name. true enables every skill from that input;
        a list enables only those skill ids. null enables every input and skill.
      '';
    };

    exclude = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Skill ids to leave out.";
    };

    targets = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        ".agents/skills"
        ".claude/skills"
      ];
      description = "Directories, relative to the user's home unless absolute, to link skills into.";
    };
  };

  config = lib.mkIf cfg.enable {
    system.activationScripts.postActivation.text = lib.mkAfter ''
      echo "linking agent skills..."
      su -l ${user} -c ${linkScript}
    '';
  };
}
