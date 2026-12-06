# agent-skills-flake

Declarative agent skills for nix-darwin. Nix discovers and selects skills; activation symlinks each one into the directories agents read.

- Inputs can be local directories or store paths (flake inputs).
- Each input chooses `mode = "symlink"` (live, editable) or `mode = "store"` (immutable copy in the Nix store).
- An allowlist selects skills. Omitted, everything is enabled.
- No Home Manager, no bundle copy.

## Use

```nix
# flake.nix
inputs.agent-skills = {
  url = "github:bwees/agent-skills-flake";
  inputs.nixpkgs.follows = "nixpkgs";
};

# where modules are assembled
modules = [
  # ...
  inputs.agent-skills.darwinModules.default
];
```

```nix
{ inputs, config, lib, ... }:
{
  programs.agent-skills = {
    enable = true;

    inputs = {
      mine = {
        path = ./.;
        link = "${config.dotfiles.root}/skills";
        flatten = true;
      };
      matt = {
        path = inputs.mattpocock-skills;
        subdir = "skills";
        flatten = true;
        allow = [ "tdd" "triage" "ask-matt" ];
      };
      golang = {
        path = inputs.samber-golang-skills;
        subdir = "skills";
        flatten = true;
      };
    };
  };
}
```

With `allow` omitted, every skill from that input is installed.

## Options

| Option | Default | Meaning |
| --- | --- | --- |
| `inputs.<name>.path` | required | Skill root Nix can read at evaluation time: a path inside the flake or a store path. |
| `inputs.<name>.link` | `null` | Live root to link to instead of `path`. Use for a local checkout so edits apply without a rebuild. |
| `inputs.<name>.subdir` | `""` | Subdirectory of `path` (and `link`) to scan. |
| `inputs.<name>.mode` | `"symlink"` | `symlink` links to the source path; `store` copies the skill into the Nix store. |
| `inputs.<name>.allow` | `null` | `null` or `true` takes every skill from the input; `false` takes none; a list takes only those ids. |
| `inputs.<name>.exclude` | `[]` | Skill ids to leave out of that input. |
| `inputs.<name>.flatten` | `false` | `true` uses the skill directory's basename as its id; `false` uses its path relative to the root (`engineering/tdd`). |
| `inputs.<name>.maxDepth` | `6` | Scan depth limit. |
| `targets` | `[ ".agents/skills" ".claude/skills" ]` | Link destinations. Relative paths resolve against the user's home; absolute paths are used as-is. |

## Modes

- `symlink` (default): the link points at `link` when set, otherwise `path`. A local checkout stays live; a flake input points at its store path.
- `store`: the skill directory is copied into the Nix store, so later edits to a local source do not apply until the next rebuild.

Nix evaluates flakes purely, so it cannot read an arbitrary path outside the flake. For a live local checkout, pass a flake-relative `path` for discovery and a `link` string for the real location. Remote skills come from flake inputs (`flake = false`), whose paths are already in the store.

## Behavior

- A directory containing `SKILL.md` is one skill. Discovery does not recurse inside it.
- Hidden directories, `node_modules`, and `*.backup` are skipped.
- Duplicate ids across or within inputs fail evaluation with both paths.
- Unknown skill ids in `allow` / `exclude` fail evaluation, naming the input.
- Links are recorded in `~/.local/state/agent-skills/links`; removing a skill from the selection removes its link on the next activation.
- A real file or directory at a link target is removed, not backed up.

## Library

The flake also exports `lib`:

```nix
let
  skills = inputs.agent-skills.lib;
  discovered = skills.discoverSources {
    mine = { path = ./. ; flatten = true; };
    matt = { path = inputs.mattpocock-skills; subdir = "skills"; allow = [ "tdd" ]; };
  };
  selected = skills.select { inherit (discovered) catalog; };
in
skills.mkLinks {
  selected = skills.materialize selected;
  targets = [ ".agents/skills" ];
}
```
