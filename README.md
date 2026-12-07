# agents-flake

Declarative coding agent config for nix-darwin and NixOS. It links one instructions file and a set of skills into Claude Code, Codex, and OpenCode.

- One option per item. A store path is linked from the store. Any other absolute path is linked live.
- Skills come from local directories or flake inputs, with per-input allow and exclude lists.
- No Home Manager.

## Use

```nix
# flake.nix
inputs.agents = {
  url = "github:bwees/skills-flake";
  inputs.nixpkgs.follows = "nixpkgs";
};

# where modules are assembled
modules = [
  # ...
  inputs.agents.darwinModules.default # or inputs.agents.nixosModules.default
];
```

On nix-darwin, the links go to `system.primaryUser`. On NixOS, set `programs.agents.user`. The links are made on activation, on every switch and boot.

```nix
{ inputs, ... }:
{
  programs.agents = {
    enable = true;

    providers = {
      claude.enable = true;
      codex.enable = true;
      opencode.enable = true;
    };

    instructions = "/Users/me/environment/agents/AGENTS.md";

    skills.inputs = {
      mine = {
        path = "/Users/me/environment/skills";
        flatten = true;
      };
      matt = {
        path = inputs.mattpocock-skills;
        subdir = "skills";
        flatten = true;
        allow = [ "tdd" "triage" ];
      };
    };
  };
}
```

## Live and store paths

`instructions`, `providers.<name>.instructions`, and `skills.inputs.<name>.path` all take a path. The location of the path sets the behavior:

| Path | Example | Behavior |
| --- | --- | --- |
| In the Nix store | `./AGENTS.md` in a flake, `inputs.foo` | Linked from the store. Skills are discovered and checked at evaluation. |
| Any other absolute path | `"/Users/me/environment/AGENTS.md"` | Linked live, so edits apply without a rebuild. Skills are discovered and checked at activation. |

Nix evaluates flakes purely, so it cannot read a live path. For a live skill input, the activation script does the discovery and checks. If a check fails, activation stops before it changes any links.

## Providers

| Provider | Instructions | Skills |
| --- | --- | --- |
| `claude` | `~/.claude/CLAUDE.md` | `~/.claude/skills` |
| `codex` | `~/.codex/AGENTS.md` | `~/.agents/skills` |
| `opencode` | `~/.config/opencode/AGENTS.md` | `~/.agents/skills` |

Each enabled provider gets the instructions link and the skill links. Providers that share a skills directory share the links.

## Options

| Option | Default | Meaning |
| --- | --- | --- |
| `user` | `system.primaryUser` on nix-darwin, none on NixOS | User whose home gets the links. |
| `instructions` | `null` | Instructions file for every enabled provider. |
| `providers.<name>.enable` | `false` | Link config for this provider. |
| `providers.<name>.instructions` | `instructions` | Instructions file for this provider only. `null` links none. |
| `providers.<name>.instructionsTarget` | see above | Instructions link path, relative to home unless absolute. |
| `providers.<name>.skillsTarget` | see above | Skills directory, relative to home unless absolute. |
| `skills.inputs.<name>.path` | required | Skill root. |
| `skills.inputs.<name>.subdir` | `""` | Subdirectory of `path` to scan. |
| `skills.inputs.<name>.allow` | `null` | `null` or `true` takes every skill; `false` takes none; a list takes only those ids. |
| `skills.inputs.<name>.exclude` | `[]` | Skill ids to leave out. |
| `skills.inputs.<name>.flatten` | `false` | `true` uses the skill directory's basename as its id; `false` uses its path relative to the root (`engineering/tdd`). |
| `skills.inputs.<name>.maxDepth` | `6` | Scan depth limit. |

## Behavior

- A directory that contains `SKILL.md` is one skill. Discovery does not go into it.
- Hidden directories, `node_modules`, and `*.backup` are skipped.
- Duplicate skill ids fail, with the inputs that have them.
- Unknown ids in `allow` or `exclude` fail, with the input name.
- A missing instructions file or skill root fails.
- Links are recorded in `~/.local/state/agents/links`. A link that leaves the config is removed on the next activation.
- A real file or directory at a link path is removed, not backed up.

## Library

The flake also exports `lib` for store inputs:

```nix
let
  agents = inputs.agents.lib;
  discovered = agents.discoverSources {
    matt = { path = inputs.mattpocock-skills; subdir = "skills"; allow = [ "tdd" ]; };
  };
in
agents.mkLinks {
  selected = agents.select { inherit (discovered) catalog; };
  targets = [ ".agents/skills" ];
}
```
