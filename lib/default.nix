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
              throw "agents: duplicate skill id '${id}' ${context}"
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

  inputRoot = input:
    let
      subdir = input.subdir or "";
    in
    if subdir == "" then toString input.path else "${toString input.path}/${subdir}";
in
{
  inherit discover inputRoot;

  isStorePath = path: lib.hasPrefix "${builtins.storeDir}/" (toString path);

  discoverSources =
    inputs:
    let
      perInput = lib.mapAttrs (
        name: input:
        let
          allow = input.allow or null;
          exclude = input.exclude or [ ];
          root = inputRoot input;

          found = discover {
            path = root;
            flatten = input.flatten or false;
            maxDepth = input.maxDepth or 6;
          };

          allowIds = if lib.isList allow then allow else [ ];
          unknownAllow = filter (id: !(found ? ${id})) allowIds;
          unknownExclude = filter (id: !(found ? ${id})) exclude;
        in
        if !(pathExists root) then
          throw "agents: input '${name}' path does not exist: ${root}"
        else if !(allow == null || lib.isBool allow || lib.isList allow) then
          throw "agents: input '${name}' allow must be true, false, null or a list of skill ids"
        else if unknownAllow != [ ] then
          throw "agents: input '${name}' allow names unknown skills: ${lib.concatStringsSep ", " unknownAllow}"
        else if unknownExclude != [ ] then
          throw "agents: input '${name}' exclude names unknown skills: ${lib.concatStringsSep ", " unknownExclude}"
        else
          lib.mapAttrs (_id: path: { inherit path allow exclude; }) found
      ) inputs;

      catalog = foldl'
        (acc: name:
          foldl'
            (inner: id:
              if inner ? ${id} then
                throw "agents: duplicate skill id '${id}' in inputs '${inner.${id}.input}' and '${name}'"
              else
                inner // { ${id} = perInput.${name}.${id} // { input = name; }; })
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

  mkLinks =
    { selected, targets }:
    foldl'
      (acc: target:
        acc
        // lib.mapAttrs' (id: entry: lib.nameValuePair "${target}/${id}" entry.path) selected)
      { }
      targets;
}
