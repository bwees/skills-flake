config=$1

state="$HOME/.local/state/agents/links"
legacy_state="$HOME/.local/state/agent-skills/links"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
skills="$work/skills"
links="$work/links"

fail() {
  echo "agents: $*" >&2
  exit 1
}

resolve() {
  case $1 in
    /*) printf '%s' "$1" ;;
    *) printf '%s/%s' "$HOME" "$1" ;;
  esac
}

contains() {
  local needle=$1 item
  shift
  for item in "$@"; do
    [ "$item" = "$needle" ] && return 0
  done
  return 1
}

discover_live() {
  local root=$1 flatten=$2 max_depth=$3

  if [ -f "$root/SKILL.md" ]; then
    printf '%s\t%s\n' "$(basename "$root")" "$root"
    return
  fi

  find "$root" -mindepth 1 -maxdepth "$((max_depth + 1))" \
    \( -type d \( -name '.*' -o -name node_modules -o -name '*.backup' \) -prune \) \
    -o \( -type f -name SKILL.md -print \) |
    sed 's|/SKILL\.md$||' |
    awk -F/ '{ print NF "\t" $0 }' | sort -n | cut -f2- |
    awk -v root="$root" -v flatten="$flatten" '
      {
        parent = $0
        while (sub(/\/[^\/]*$/, "", parent)) if (parent in kept) next
        kept[$0] = 1
        if (flatten == "true") { id = $0; sub(/.*\//, "", id) }
        else id = substr($0, length(root) + 2)
        print id "\t" $0
      }'
}

add_live_input() {
  local input=$1 name root flatten max_depth allow_mode id path dup
  local -a allow exclude found_ids

  name=$(jq -r '.name' <<<"$input")
  root=$(jq -r '.root' <<<"$input")
  flatten=$(jq -r '.flatten' <<<"$input")
  max_depth=$(jq -r '.maxDepth' <<<"$input")
  allow_mode=$(jq -r '.allow | if . == null or . == true then "all" elif . == false then "none" else "list" end' <<<"$input")
  mapfile -t allow < <(jq -r '.allow | if type == "array" then .[] else empty end' <<<"$input")
  mapfile -t exclude < <(jq -r '.exclude[]' <<<"$input")

  [ -d "$root" ] || fail "input '$name' path does not exist: $root"

  discover_live "$root" "$flatten" "$max_depth" >"$work/found"
  mapfile -t found_ids < <(cut -f1 "$work/found")

  dup=$(printf '%s\n' "${found_ids[@]}" | sort | uniq -d | head -n1)
  [ -z "$dup" ] || fail "duplicate skill id '$dup' under $root"

  for id in "${allow[@]}"; do
    contains "$id" "${found_ids[@]}" || fail "input '$name' allow names unknown skill: $id"
  done
  for id in "${exclude[@]}"; do
    contains "$id" "${found_ids[@]}" || fail "input '$name' exclude names unknown skill: $id"
  done

  while IFS=$'\t' read -r id path; do
    case $allow_mode in
      none) continue ;;
      list) contains "$id" "${allow[@]}" || continue ;;
    esac
    contains "$id" "${exclude[@]}" && continue
    printf '%s\t%s\t%s\n' "$name" "$id" "$path" >>"$skills"
  done <"$work/found"
}

jq -r '.storeSkills[] | [.input, .id, .path] | @tsv' "$config" >"$skills"

while IFS= read -r input; do
  add_live_input "$input"
done < <(jq -c '.liveInputs[]' "$config")

dup=$(cut -f2 "$skills" | sort | uniq -d | head -n1)
if [ -n "$dup" ]; then
  fail "duplicate skill id '$dup' in inputs $(awk -F'\t' -v id="$dup" '$2 == id { print $1 }' "$skills" | paste -sd, -)"
fi

: >"$links"
while IFS=$'\t' read -r target source; do
  [ -e "$source" ] || fail "instructions file does not exist: $source"
  printf '%s\t%s\n' "$(resolve "$target")" "$source" >>"$links"
done < <(jq -r '.instructions[] | [.target, .source] | @tsv' "$config")

while IFS= read -r target; do
  while IFS=$'\t' read -r _input id path; do
    printf '%s/%s\t%s\n' "$(resolve "$target")" "$id" "$path" >>"$links"
  done <"$skills"
done < <(jq -r '.skillTargets[]' "$config")

for previous in "$state" "$legacy_state"; do
  [ -f "$previous" ] || continue
  while IFS=$'\t' read -r target source; do
    still_linked=$(awk -F'\t' -v t="$target" '$1 == t' "$links")
    if [ -z "$still_linked" ] && [ "$(readlink "$target" || true)" = "$source" ]; then
      echo "removing stale link $target"
      rm -f "$target"
    fi
  done <"$previous"
done

while IFS=$'\t' read -r target source; do
  mkdir -p "$(dirname "$target")"
  if [ -e "$target" ] && [ ! -L "$target" ]; then
    echo "removing conflicting $target"
    rm -rf "$target"
  fi
  ln -sfn "$source" "$target"
done <"$links"

mkdir -p "$(dirname "$state")"
install -m 644 "$links" "$state"
rm -f "$legacy_state"
