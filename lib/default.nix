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
          sourceRoot = if subdir == "" then toString input.path else "${toString input.path}/${subdir}";
          linkRoot =
            if input.link == null then
              sourceRoot
            else if subdir == "" then
              toString input.link
            else
              "${toString input.link}/${subdir}";
        in
        if !(pathExists sourceRoot) then
          throw "agent-skills: input '${name}' path does not exist: ${sourceRoot}"
        else
          lib.mapAttrs (
            _id: abs:
            let
              relative = if abs == sourceRoot then "" else lib.removePrefix "${sourceRoot}/" abs;
            in
            {
              inherit relative;
              link = if relative == "" then linkRoot else "${linkRoot}/${relative}";
              path = abs;
            }
          ) (discover {
            path = sourceRoot;
            flatten = input.flatten or false;
            maxDepth = input.maxDepth or 6;
          })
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
    {
      catalog,
      inputNames ? lib.unique (map (entry: entry.input) (lib.attrValues catalog)),
      allow ? null,
      exclude ? [ ],
    }:
    let
      allowMap = if allow == null then lib.genAttrs inputNames (_: true) else allow;
      unknownInputs = filter (name: !(lib.elem name inputNames)) (attrNames allowMap);

      allowedIds = lib.concatMap (
        name:
        let
          value = allowMap.${name};
        in
        if value == true then
          attrNames (lib.filterAttrs (_: entry: entry.input == name) catalog)
        else if lib.isList value then
          map
            (id:
              if !(catalog ? ${id}) then
                throw "agent-skills: allow.${name} names unknown skill '${id}'"
              else if catalog.${id}.input != name then
                throw "agent-skills: allow.${name} names skill '${id}' from input '${catalog.${id}.input}'"
              else
                id)
            value
        else
          throw "agent-skills: allow.${name} must be true or a list of skill ids"
      ) (attrNames allowMap);

      unknownExclude = filter (id: !(catalog ? ${id})) exclude;
      selected = lib.subtractLists exclude (lib.unique allowedIds);
    in
    if unknownInputs != [ ] then
      throw "agent-skills: allow names unknown inputs: ${lib.concatStringsSep ", " unknownInputs}"
    else if unknownExclude != [ ] then
      throw "agent-skills: exclude names unknown skills: ${lib.concatStringsSep ", " unknownExclude}"
    else
      lib.filterAttrs (id: _: lib.elem id selected) catalog;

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
