{ lib }:
let
  inherit (builtins)
    attrNames
    baseNameOf
    filter
    foldl'
    pathExists
    readDir
    toString
    ;

  isDir = type: type == "directory";
  isSkillDir = entries: entries ? "SKILL.md" && entries."SKILL.md" == "regular";
  skipName = name:
    lib.hasPrefix "." name
    || name == "node_modules"
    || lib.hasSuffix ".backup" name;

  mergeDiscovered = context: catalogs:
    foldl'
      (acc: catalog:
        foldl'
          (inner: id:
            if inner ? ${id} then
              throw "agent-skills: duplicate skill id '${id}' ${context}"
            else
              inner // { ${id} = catalog.${id}; })
          acc
          (attrNames catalog))
      { }
      catalogs;

  discoverAt =
    { root, flatten, maxDepth }:
    rel: depth:
    let
      abs = if rel == "" then root else "${root}/${rel}";
      entries = readDir abs;
      name = baseNameOf (builtins.unsafeDiscardStringContext abs);
      id = if flatten then name else if rel == "" then name else rel;

      children =
        if isSkillDir entries || depth >= maxDepth then
          [ ]
        else
          map
            (child: if rel == "" then child else "${rel}/${child}")
            (filter (child: isDir entries.${child} && !(skipName child)) (attrNames entries));

      childCatalogs = map (child: discoverAt { inherit root flatten maxDepth; } child (depth + 1)) children;
    in
    if isSkillDir entries then
      { ${id} = abs; }
    else
      mergeDiscovered "under ${root}" childCatalogs;

  discover =
    { path, flatten ? false, maxDepth ? 6 }:
    discoverAt
      {
        root = toString path;
        inherit flatten maxDepth;
      }
      ""
      0;

  sanitize = id: lib.replaceStrings [ "/" ] [ "-" ] id;
in
{
  inherit discover;

  discoverSources =
    inputs:
    let
      perInput = lib.mapAttrs (
        name: input:
        let
          subdir = input.subdir or "";
          allow = input.allow or null;
          exclude = input.exclude or [ ];
          sourceRoot = if subdir == "" then toString input.path else "${toString input.path}/${subdir}";
          linkRoot =
            if input.link == null then
              sourceRoot
            else if subdir == "" then
              toString input.link
            else
              "${toString input.link}/${subdir}";

          found = discover {
            path = sourceRoot;
            flatten = input.flatten or false;
            maxDepth = input.maxDepth or 6;
          };

          allowIds = if lib.isList allow then allow else [ ];
          unknownAllow = filter (id: !(found ? ${id})) allowIds;
          unknownExclude = filter (id: !(found ? ${id})) exclude;
        in
        if !(pathExists sourceRoot) then
          throw "agent-skills: input '${name}' path does not exist: ${sourceRoot}"
        else if !(allow == null || lib.isBool allow || lib.isList allow) then
          throw "agent-skills: input '${name}' allow must be true, false, null or a list of skill ids"
        else if unknownAllow != [ ] then
          throw "agent-skills: input '${name}' allow names unknown skills: ${lib.concatStringsSep ", " unknownAllow}"
        else if unknownExclude != [ ] then
          throw "agent-skills: input '${name}' exclude names unknown skills: ${lib.concatStringsSep ", " unknownExclude}"
        else
          lib.mapAttrs (
            _id: abs:
            let
              relative = if abs == sourceRoot then "" else lib.removePrefix "${sourceRoot}/" abs;
            in
            {
              inherit relative allow exclude;
              link = if relative == "" then linkRoot else "${linkRoot}/${relative}";
              path = abs;
            }
          ) found
      ) inputs;

      catalog = foldl'
        (acc: name:
          foldl'
            (inner: id:
              if inner ? ${id} then
                throw "agent-skills: duplicate skill id '${id}' in inputs '${inner.${id}.input}' and '${name}'"
              else
                inner // {
                  ${id} = perInput.${name}.${id} // {
                    input = name;
                    mode = inputs.${name}.mode or "symlink";
                  };
                })
            acc
            (attrNames perInput.${name}))
        { }
        (attrNames perInput);
    in
    {
      inherit perInput catalog;
    };

  select =
    { catalog }:
    lib.filterAttrs (
      id: entry:
      let
        allowed = if lib.isList entry.allow then lib.elem id entry.allow else entry.allow != false;
      in
      allowed && !(lib.elem id entry.exclude)
    ) catalog;

  materialize =
    selected:
    lib.mapAttrs (
      id: entry:
      if entry.mode == "symlink" then
        entry // { path = entry.link; }
      else if entry.mode == "store" then
        entry
        // {
          path = builtins.path {
            path = entry.path;
            name = "agent-skill-${sanitize id}";
          };
        }
      else
        throw "agent-skills: skill '${id}' has invalid mode '${entry.mode}' (expected symlink or store)"
    ) selected;

  mkLinks =
    { selected, targets }:
    foldl'
      (acc: target:
        acc
        // lib.mapAttrs' (id: entry: lib.nameValuePair "${target}/${id}" entry.path) selected)
      { }
      targets;
}
