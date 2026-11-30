# shellcheck shell=bash
# Shared by the unprivileged caller, the dispatcher and the bootstrap stream.

system_directory() {
  if ((EUID != 0)) && [[ -v OMARCHY_TOOL_PRIV && -n ${OMARCHY_TOOL_SYSTEM_DIR:-} ]]; then
    printf '%s\n' "$OMARCHY_TOOL_SYSTEM_DIR"
  else
    printf '/usr/local/lib/omarchy-tool\n'
  fi
}

system_trusted() {
  local path=$1 owner mode
  [[ ! -L $path ]] || return 1
  read -r owner mode < <(stat -c '%u %a' -- "$path" 2>/dev/null) || return 1
  (( (8#$mode & 022) == 0 )) || return 1
  [[ $owner == 0 ]] && return 0
  # The sandbox may map the host root to an unmapped UID.
  ((EUID != 0)) && [[ ${OMARCHY_TOOL_TRUSTED_UID:-} == "$EUID" ]] &&
    [[ $owner == "$EUID" || $owner == "$(stat -c %u /)" ]]
}

system_trusted_tree() {
  local path=$1
  [[ $path == /* && $(realpath -e -- "$path" 2>/dev/null) == "$path" ]] || return 1
  while :; do
    # Scratch trees in tests are inside a private directory under /tmp.
    if [[ $path == /tmp && ${OMARCHY_TOOL_TRUSTED_UID:-} == "$EUID" ]] && ((EUID != 0)); then
      return 0
    fi
    [[ -d $path ]] && system_trusted "$path" || return 1
    [[ $path == / ]] && return 0
    path=${path%/*}
    path=${path:-/}
  done
}

system_lock() {
  local lock="${1%/*}/.omarchy-tool.lock"
  if ((EUID == 0)); then lock=/run/omarchy-tool.lock; fi
  system_trusted_tree "${lock%/*}" || return 1
  if [[ ! -e $lock && ! -L $lock ]]; then
    (umask 077; set -o noclobber; : >"$lock") 2>/dev/null || [[ -f $lock ]] || return 1
  fi
  [[ -f $lock ]] && system_trusted "$lock" && [[ $(stat -c '%a' -- "$lock") == 600 ]] || return 1
  exec 9<"$lock" || return
  /usr/bin/flock -x 9
}
