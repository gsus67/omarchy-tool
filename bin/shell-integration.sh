# shellcheck shell=bash

tool_lock_dir() {
  local runtime=${XDG_RUNTIME_DIR:-$1}
  (umask 077; mkdir -p -- "$runtime") || return 1
  printf '%s\n' "$runtime"
}

# In the given mode, rewrite <shell.json> through a jq filter and its arguments,
# one writer at a time, and only when the result differs. The new file is
# written next to the real file (shell.json may be a link) with its mode,
# then moved over it, so Omarchy's shell never reads half a file.
shell_json_update() (
  local shell_json=$1 mode=$2 filter=$3 target directory temp
  local attempt before same rc signature='%d:%i:%f:%s:%y:%z'
  shift 3
  [[ -f $shell_json ]] || exit 0
  target=$(readlink -f -- "$shell_json") || exit 1
  directory=$(dirname -- "$target")
  # All invocations lock the destination directory, even across different XDG
  # sessions. The directory inode survives the replacement of shell.json.
  exec 6<"$directory"
  flock -w 30 6 || exit 1
  [[ $(readlink -f -- "$shell_json") == "$target" ]] || exit 1
  [[ -f $target ]] || exit 0
  temp=$(mktemp -d -- "$directory/.omarchy-tool-shell.XXXXXX") || exit 1
  trap 'rm -rf -- "$temp"' EXIT
  for ((attempt = 0; attempt < 3; attempt++)); do
    before=$(stat -c "$signature" -- "$target") || continue
    cat -- "$target" >"$temp/original.json" || continue
    rm -f -- "$temp/shell.json" || exit 1
    same=false
    rc=0
    jq "$@" "$filter" "$temp/original.json" >"$temp/shell.json" || rc=$?
    if ((rc == 0)) && [[ -s $temp/shell.json ]]; then
      if jq -e -n --slurpfile old "$temp/original.json" --slurpfile new "$temp/shell.json" '$old == $new' >/dev/null; then
        same=true
      else
        chmod --reference="$target" -- "$temp/shell.json" || rc=$?
      fi
    fi
    # Omarchy does not take our lock. Check the snapshot and its metadata
    # just before replacing it. A write between the check and mv can still race.
    [[ $(readlink -f -- "$shell_json") == "$target" ]] || exit 1
    cmp -s -- "$temp/original.json" "$target" || continue
    [[ $(stat -c "$signature" -- "$target") == "$before" ]] || continue
    ((rc == 0)) || exit "$rc"
    if [[ ! -s $temp/shell.json ]]; then
      if [[ $mode == remove ]] && jq -se 'length == 0' "$temp/original.json" >/dev/null; then
        exit 0
      fi
      printf 'omarchy-tool: %s: %s\n' "$shell_json" "$(tool_text 'jq no produjo un documento JSON')" >&2
      exit 1
    fi
    if [[ $same == false ]]; then
      mv -fT -- "$temp/shell.json" "$target" || exit 1
    fi
    exit 0
  done
  exit 1
)

# A widget upgrade moves inline settings into the service entry. Existing
# service settings take precedence, and the service keeps its position.
# Removing an installation removes only its own references.
shell_app_entry() {
  local shell_json=$1 mode=$2 id=$3
  shell_json_update "$shell_json" "$mode" '
    if $mode == "remove" then
      if (.plugins? | type) == "array" then
        .plugins |= map(select((.id? // "") != $id))
      else . end
    else
      (reduce (.bar.layout? | objects | .[] | arrays | .[] | select(.id? == $id)) as $widget
        ({id: $id}; $widget * .)) as $entry
      | (.plugins // []) as $list
      | ([$list | to_entries[] | select((.value.id? // "") == $id) | .key] | first) as $at
      | .plugins = if $at == null then $list + [$entry]
        else [$list | to_entries[]
          | if .key == $at then $entry * .value
            elif (.value.id? // "") != $id then .value
            else empty end]
        end
    end
    | if (.bar.layout? | type) == "object" then
      .bar.layout |= with_entries(
        if (.value | type) == "array" then
          .value |= map(select((.id? // "") != $id))
        else . end)
    else . end
  ' --arg mode "$mode" --arg id "$id"
}
