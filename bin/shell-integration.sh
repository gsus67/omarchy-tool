# shellcheck shell=bash

tool_lock_dir() {
  local runtime=${XDG_RUNTIME_DIR:-$1}
  (umask 077; mkdir -p -- "$runtime") || return 1
  printf '%s\n' "$runtime"
}

# The line omarchy-tool (up to v0.0.49) added to hyprland.lua to load its
# omarchy-tool.lua.
# shellcheck disable=SC2034 # Used by bin/gfa-tool and bin/uninstall.sh.
HYPR_OLD_LOADER_MARK="-- Added by omarchy-tool: keyboard shortcuts of its features, loaded only while they exist."

# hypr_loader_remove <hyprland.lua> <mark> <file name>: drop the mark line and
# the line after it when that one loads <file name>. Every other line stays.
# hyprland.lua may be a link (dotfiles): the new text is written next to the
# real file with its mode and moved over it, so the link stays a link.
hypr_loader_remove() {
  local main=$1 mark=$2 name=$3 target tmp
  [[ -f $main ]] && grep -qF -- "$mark" "$main" || return 0
  target=$(readlink -f -- "$main") && [[ -f $target ]] || return 1
  tmp=$(mktemp "$target.XXXXXX") || return 1
  if ! awk -v mark="$mark" -v name="$name" '
    $0 == mark { skip = 1; next }
    skip && index($0, name) { skip = 0; next }
    { skip = 0; lines[++n] = $0 }
    END {
      while (n > 0 && lines[n] == "") n--
      for (i = 1; i <= n; i++) print lines[i]
    }
  ' "$target" >"$tmp" || ! chmod --reference="$target" -- "$tmp" ||
    ! mv -f -T -- "$tmp" "$target"; then
    rm -f -- "$tmp"
    return 1
  fi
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
      printf 'gfa-tool: %s: %s\n' "$shell_json" "$(tool_text 'jq no produjo un documento JSON')" >&2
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
