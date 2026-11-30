# shellcheck shell=bash
# Module: windows-disks
#
# Shares up to two of the user's disks with Omarchy's Windows VM the same way
# Omarchy shares ~/Windows: as Samba folders on \\host.lan (Data2 and Data3),
# which Windows can give a drive letter. dockurr/windows serves /shared2 and
# /shared3 when they are mounted, so this module adds those two bind lines to
# Omarchy's root-owned compose (compose_sync in bin/omarchy-tool, through
# bin/compose-edit.sh under pkexec). Changes reach Windows the next time the
# VM starts.
#
# Drive letters: Windows only maps \\host.lan\Data to Z: once, at install. For
# ours the module drops "Omarchy Tool/Discos" into that same Shared folder (~/Windows)
# with "Activar discos" (the same `net use ... /persistent:yes` plus a desktop
# shortcut) and "Quitar discos", which the user runs once inside Windows.

WINDOWS_DISKS_DESKTOP="${OMARCHY_TOOL_APPLICATIONS_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/applications}/windows-vm.desktop"
WINDOWS_DISKS_MAX=2
WINDOWS_DISKS_SHARED=$(windows_shared_path "$COMPOSE_FILE")
WINDOWS_DISKS_LETTERS="XYWVUTSRQPONMLKJIHGFED"

windows_disks_enabled() {
  [[ $(config_get '.modules["windows-disks"].enabled // false') == true ]]
}

# Disk names are only labels in the panel; keep them to safe characters.
windows_disks_valid_name() {
  [[ $1 =~ ^[A-Za-z0-9._-][A-Za-z0-9\ ._-]{0,31}$ ]]
}

windows_disks_share_reason() {
  share_path_reason "$1"
}

windows_disks_valid_path() {
  [[ -z $(windows_disks_share_reason "$1") ]]
}

# Prefer the actual binds where the compose is readable. Other sessions
# have only the applied record, including the pre-USB format.
windows_disks_applied_problem() {
  [[ -f $COMPOSE_FILE ]] || return 0
  local path reason offline=false
  while IFS= read -r path; do
    reason=$(windows_disks_share_reason "$path")
    case $reason in
      '') ;;
      missing|unmounted) offline=true ;;
      *) printf 'unsafe\n'; return ;;
    esac
  done < <(
    if [[ -r $COMPOSE_FILE ]]; then
      if [[ $COMPOSE_FILE == "$WINDOWS_VM_COMPOSE" ]]; then
        windows_vm_extra_shares "$COMPOSE_FILE"
      else
        sed -n -E 's@^[[:space:]]*-[[:space:]]+"?(.*):/shared[23]"?[[:space:]]*$@\1@p' -- "$COMPOSE_FILE"
      fi
    else
      local record
      record=$(compose_record)
      if [[ -f $record ]]; then
        sed -n '2,$s/^--share //p' -- "$record"
      fi
      if [[ -f $STATE_DIR/windows-disks.applied ]]; then
        tail -n +2 -- "$STATE_DIR/windows-disks.applied"
      fi
    fi
  )
  # Docker may create a missing bind source or use the directory left
  # underneath an unmounted disk. Retire the bind while keeping the choice.
  if [[ $offline == true ]]; then printf 'offline\n'; fi
}

# Drop trailing slashes, so /mnt/datos/ and /mnt/datos are one disk.
windows_disks_normalize() {
  local path=$1
  while [[ $path == */ ]]; do path=${path%/}; done
  printf '%s\n' "$path"
}

windows_disks_candidates_json() {
  findmnt -lJ -o TARGET,SOURCE,FSTYPE,LABEL,SIZE 2>/dev/null |
    jq -c '[.filesystems[]?
      | select(.target | test("^/(mnt|media|run/media)/"))
      | select(.fstype | test("^(tmpfs|devtmpfs|overlay|squashfs|autofs)$") | not)
      | {path: .target, label: (.label // ""), size: (.size // ""), fstype: (.fstype // ""), source: (.source // "")}]
      | unique_by(.path)' 2>/dev/null || echo '[]'
}

# Only eligible rows consume a Windows share number. Keep the path as an
# individual value even if the older configuration contains control bytes.
windows_disks_share_rows() {
  windows_disks_enabled || return 0
  local letter name path count=0
  while IFS= read -r -d '' letter && IFS= read -r -d '' name && IFS= read -r -d '' path; do
    windows_disks_valid_path "$path" || continue
    printf '%s\0%s\0%s\0' "$letter" "$name" "$path"
    count=$((count + 1))
    ((count < WINDOWS_DISKS_MAX)) || break
  done < <(windows_disks_saved)
}

windows_disks_compose_args() {
  local letter name path
  while IFS= read -r -d '' letter && IFS= read -r -d '' name && IFS= read -r -d '' path; do
    printf '%s\n' "--share $path"
  done < <(windows_disks_share_rows)
}

# Free letter for a new disk: the first of X, Y, W, ... not taken by another
# saved disk (Z: is Omarchy's own Shared).
windows_disks_free_letter() {
  local taken i letter
  taken=$(config_get -r '.modules["windows-disks"].disks // [] | .[] | select(.path != $path) | .letter // empty' --arg path "${1:-}")
  for ((i = 0; i < ${#WINDOWS_DISKS_LETTERS}; i++)); do
    letter=${WINDOWS_DISKS_LETTERS:i:1}
    grep -qxF -- "$letter" <<<"$taken" || { echo "$letter"; return; }
  done
  return 1
}

# Keep ~/Windows/Omarchy Tool/Discos in step: the scripts plus discos.txt while disks
# are shared. Otherwise only what Windows needs to undo letters it was given
# (.letras-puestas, written by Activar), or nothing at all.
windows_disks_sync_windows_folder() {
  local root="$WINDOWS_DISKS_SHARED/Omarchy Tool" index=2 letter name path f
  local folder="$root/Discos"
  # v0.0.9-v0.0.18 kept these right in Omarchy Tool; move them, marker included.
  for f in omarchy-tool.ps1 "Activar discos.cmd" "Quitar discos.cmd" discos.txt .plugin-activo .letras-puestas; do
    if [[ -e $root/$f ]]; then
      mkdir -p -- "$folder"
      mv -f -- "$root/$f" "$folder/$f"
    fi
  done
  if [[ $(windows_disks_compose_args) != "" && -f $COMPOSE_FILE && -d $WINDOWS_DISKS_SHARED ]]; then
    mkdir -p -- "$folder"
    cp -f -- "$TOOL_DIR/windows/omarchy-tool.ps1" "$TOOL_DIR/windows/Activar discos.cmd" \
      "$TOOL_DIR/windows/Quitar discos.cmd" "$folder/"
    : >"$folder/discos.txt"
    while IFS= read -r -d '' letter && IFS= read -r -d '' name && IFS= read -r -d '' path; do
      printf '%s|\\\\host.lan\\Data%s|%s\r\n' "$letter" "$index" "$name" >>"$folder/discos.txt"
      index=$((index + 1))
    done < <(windows_disks_share_rows)
    : >"$folder/.plugin-activo"
  elif [[ -d $folder ]]; then
    windows_disks_retire_windows_folder "$folder"
  fi
}

# The folder is shared with other modules: drop only our files, and the folder
# once nothing is left in it.
windows_disks_retire_windows_folder() {
  local folder=$1
  rm -f -- "$folder/.plugin-activo" "$folder/Activar discos.cmd" "$folder/discos.txt"
  if [[ ! -e $folder/.letras-puestas ]]; then
    rm -f -- "$folder/omarchy-tool.ps1" "$folder/Quitar discos.cmd"
  fi
  rmdir -- "$folder" "${folder%/*}" 2>/dev/null || true
}

# v0.0.1-v0.0.6 shared disks over RDP through a launcher in windows-vm.desktop.
# Hand the entry back to Omarchy and drop that launcher.
windows_disks_cleanup_rdp() {
  local launcher="$STATE_DIR/windows-vm-launch" saved="$STATE_DIR/windows-vm.exec" restore tmp
  if [[ -f $WINDOWS_DISKS_DESKTOP ]] && grep '^Exec=' "$WINDOWS_DISKS_DESKTOP" | grep -qF -- "$launcher"; then
    restore="uwsm app -- omarchy-windows-vm launch"
    [[ -s $saved ]] && restore=$(head -n1 "$saved")
    tmp=$(mktemp "$WINDOWS_DISKS_DESKTOP.XXXXXX")
    awk -v exec_line="Exec=$restore" '!done && /^Exec=/ { print exec_line; done = 1; next } { print }' \
      "$WINDOWS_DISKS_DESKTOP" >"$tmp"
    chmod --reference="$WINDOWS_DISKS_DESKTOP" -- "$tmp" 2>/dev/null || true
    mv -f -- "$tmp" "$WINDOWS_DISKS_DESKTOP"
  fi
  rm -f -- "$launcher" "$saved"
}

# Disks saved before letters existed (v0.0.7-v0.0.8) get a free one each.
windows_disks_fill_letters() {
  local path letter
  while IFS= read -r path; do
    letter=$(windows_disks_free_letter "$path") || return 0
    config_update '.modules["windows-disks"].disks |= map(if .path == $path then .letter = $letter else . end)' \
      --arg path "$path" --arg letter "$letter"
  done < <(config_get -r '.modules["windows-disks"].disks // [] | .[] | select(.letter == null) | .path')
}

# Only with a Windows VM installed.
windows_disks_available() {
  if [[ $COMPOSE_FILE == "$WINDOWS_VM_COMPOSE" ]]; then
    windows_vm_installed
  else
    [[ -f $COMPOSE_FILE ]]
  fi
}

windows_disks_apply() {
  windows_disks_cleanup_rdp
  windows_disks_fill_letters
  compose_sync || fail "no se pudo cambiar la configuración de Windows"
  windows_disks_sync_windows_folder
}

windows_disks_status() {
  local installed=false enabled=false applied=false unsafe=false disks='[]' candidates index=2 problem
  [[ -f $COMPOSE_FILE ]] && installed=true
  windows_disks_enabled && enabled=true
  problem=$(windows_disks_applied_problem)
  if [[ $problem == unsafe ]]; then
    unsafe=true
  elif [[ -z $problem ]] && compose_in_sync --share; then
    applied=true
  fi

  local name path letter reason shareable share
  while IFS= read -r -d '' letter && IFS= read -r -d '' name && IFS= read -r -d '' path; do
    [[ -n $path ]] || continue
    reason=$(windows_disks_share_reason "$path")
    shareable=false
    share=''
    if [[ -z $reason && $index -lt $((2 + WINDOWS_DISKS_MAX)) ]]; then
      shareable=true
      share="\\\\host.lan\\Data$index"
      index=$((index + 1))
    fi
    disks=$(jq -c --arg name "$name" --arg path "$path" --arg letter "$letter" --arg reason "$reason" \
      --argjson shareable "$shareable" --arg share "$share" \
      '. + [{name: $name, path: $path, letter: $letter, available: $shareable,
        shareable: $shareable, reason: $reason, share: $share}]' <<<"$disks")
  done < <(windows_disks_saved)

  local candidate path_reason
  candidates='[]'
  while IFS= read -r candidate; do
    IFS= read -r -d '' path < <(jq -j '.path + "\u0000"' <<<"$candidate")
    path_reason=$(windows_disks_share_reason "$path")
    candidates=$(jq -c --argjson candidate "$candidate" --arg reason "$path_reason" \
      '. + [$candidate + {shareable: ($reason == ""), reason: $reason}]' <<<"$candidates")
  done < <(windows_disks_candidates_json | jq -c '.[]')
  jq -n --argjson enabled "$enabled" --argjson installed "$installed" --argjson applied "$applied" \
    --argjson unsafe "$unsafe" --argjson disks "$disks" --argjson candidates "$candidates" --argjson max "$WINDOWS_DISKS_MAX" \
    --argjson lettersSet "$([[ -e "$WINDOWS_DISKS_SHARED/Omarchy Tool/Discos/.letras-puestas" ]] && echo true || echo false)" \
    '{enabled: $enabled, vmInstalled: $installed, applied: $applied, unsafeApplied: $unsafe, max: $max,
      disks: $disks, lettersSet: $lettersSet,
      candidates: [$candidates[] | . as $c | . + {selected: any($disks[]; .path == $c.path)}]}'
}

windows_disks_saved() {
  config_get -j '.modules["windows-disks"].disks // [] | .[] |
    select([.name, .path, (.letter // "X")] | all(if type == "string" then contains("\u0000") | not else false end)) |
    (.letter // "X") + "\u0000" + .name + "\u0000" + .path + "\u0000"'
}

windows_disks_enable() {
  config_update '.modules["windows-disks"].enabled = true'
  windows_disks_apply
}

windows_disks_disable() {
  config_update '.modules["windows-disks"].enabled = false'
  windows_disks_apply
}

# add <path> [name]
windows_disks_add() {
  local path=${1:-} name=${2:-} count reason
  [[ -n $path ]] || fail "usage: omarchy-tool windows-disks add <path> [name]"
  share_path_chars "$path" || fail "$(share_path_message chars "$path")"
  path=$(windows_disks_normalize "$path")
  reason=$(windows_disks_share_reason "$path")
  [[ -z $reason ]] || fail "$(share_path_message "$reason" "$path")"
  count=$(config_get '[.modules["windows-disks"].disks // [] | .[] | select(.path != $path)] | length' --arg path "$path")
  ((count < WINDOWS_DISKS_MAX)) || fail "$(tool_text 'máximo %1 discos; quita uno antes' "$WINDOWS_DISKS_MAX")"
  if [[ -z $name ]]; then
    name=$(findmnt -no LABEL --target "$path" 2>/dev/null | head -n1 || true)
    [[ -n $name && $(findmnt -no TARGET --target "$path" | head -n1) == "$path" ]] || name=$(basename -- "$path")
  fi
  name=$(tr -c 'A-Za-z0-9 ._\n-' '_' <<<"$name" | head -c 32)
  windows_disks_valid_name "$name" || fail "$(tool_text 'invalid name: %1' "$name")"
  local letter
  letter=$(config_get -r '.modules["windows-disks"].disks // [] | .[] | select(.path == $path) | .letter // empty' --arg path "$path")
  [[ -n $letter ]] || letter=$(windows_disks_free_letter "$path") || fail "no quedan letras libres"
  # A disk already saved keeps its place: the order decides Data2 and Data3.
  config_update '.modules["windows-disks"].disks |= (. // [] |
      if any(.[]; .path == $path)
      then map(if .path == $path then .name = $name | .letter = $letter else . end)
      else . + [{name: $name, path: $path, letter: $letter}] end)' \
    --arg path "$path" --arg name "$name" --arg letter "$letter"
  windows_disks_apply
}

# letter <path> <D-Y>: the drive letter Windows gives this disk. "next" picks
# the following free one.
windows_disks_letter() {
  local path=${1:-} letter=${2:-} current i
  [[ -n $path && -n $letter ]] || fail "usage: omarchy-tool windows-disks letter <path> <D-Y|next>"
  path=$(windows_disks_normalize "$path")
  current=$(config_get -r '.modules["windows-disks"].disks // [] | .[] | select(.path == $path) | .letter // "X"' --arg path "$path")
  [[ -n $current ]] || fail "$(tool_text 'ese disco no está marcado: %1' "$path")"
  if [[ $letter == next ]]; then
    local taken pos
    taken=$(config_get -r '.modules["windows-disks"].disks // [] | .[] | select(.path != $path) | .letter // empty' --arg path "$path")
    pos=$(( $(expr index "$WINDOWS_DISKS_LETTERS" "$current") ))
    for ((i = 0; i < ${#WINDOWS_DISKS_LETTERS}; i++)); do
      letter=${WINDOWS_DISKS_LETTERS:(pos + i) % ${#WINDOWS_DISKS_LETTERS}:1}
      grep -qxF -- "$letter" <<<"$taken" || break
    done
  fi
  letter=${letter^^}
  letter=${letter%:}
  [[ $letter =~ ^[D-Y]$ ]] || fail "$(tool_text 'letra no válida: %1 (de D a Y; Z es la de Omarchy)' "$letter")"
  config_get -e 'any(.modules["windows-disks"].disks // [] | .[]; .path != $path and .letter == $letter) | not' \
    --arg path "$path" --arg letter "$letter" >/dev/null || fail "$(tool_text 'la letra %1: ya la usa otro disco' "$letter")"
  config_update '.modules["windows-disks"].disks |= map(if .path == $path then .letter = $letter else . end)' \
    --arg path "$path" --arg letter "$letter"
  windows_disks_sync_windows_folder
}

# remove <path>
windows_disks_remove() {
  local path=${1:-} normalized
  [[ -n $path ]] || fail "usage: omarchy-tool windows-disks remove <path>"
  normalized=$path
  while [[ $normalized == */ ]]; do normalized=${normalized%/}; done
  # shellcheck disable=SC2016 # $path and $normalized are jq arguments.
  config_update '.modules["windows-disks"].disks |= (. // [] | map(select(.path != $path and .path != $normalized)))' \
    --arg path "$path" --arg normalized "$normalized"
  windows_disks_apply
}
