# shellcheck shell=bash
# A bind source is re-resolved by Docker on every start. Only the leaf may
# belong to the user, and its name must be literal in the Compose file.

share_path_chars() {
  local LC_ALL=C.UTF-8 forbidden='"\:,#$'
  [[ $1 != *["$forbidden"]* && $1 != *[![:print:]]* ]]
}

share_account_home() {
  local uid=$EUID home
  if ((EUID == 0)); then
    uid=${PKEXEC_UID:-}
    [[ $uid =~ ^[1-9][0-9]*$ ]] || return 1
  fi
  IFS=: read -r _ _ _ _ _ home _ < <(/usr/bin/getent passwd "$uid") || return 1
  printf '%s\n' "$home"
}

share_path_reason() {
  local path=$1 parent ancestor resolved share_base allowed=false home=false
  local -a bases=()
  if ! share_path_chars "$path"; then
    printf 'chars\n'
    return
  fi
  parent=${path%/*}
  if [[ $path != /* || $path == */ || $path == *//* || $path == */. || $path == */.. ||
        $path == */./* || $path == */../* ]]; then
    printf 'nested\n'
    return
  fi

  if ((EUID != 0)) && [[ -v OMARCHY_TOOL_PRIV && -n ${OMARCHY_TOOL_SHARE_BASES:-} ]]; then
    IFS=: read -r -a bases <<<"$OMARCHY_TOOL_SHARE_BASES"
    for share_base in "${bases[@]}"; do
      if [[ $parent == "$share_base" ]]; then
        if [[ ${share_base##*/} == home ]]; then
          [[ $path == "$HOME" ]] || break
          home=true
        fi
        allowed=true
        break
      fi
    done
  else
    case $parent in
      /home) if [[ $path == "$(share_account_home)" ]]; then allowed=true home=true; fi ;;
      /mnt|/media) allowed=true ;;
      /run/media/*) [[ ${parent#/run/media/} == */* ]] || allowed=true ;;
    esac
  fi
  if [[ $allowed != true ]]; then
    printf 'nested\n'
    return
  fi

  resolved=$(realpath -m -- "$parent" 2>/dev/null) || resolved=''
  if [[ -L $path || $resolved != "$parent" ]]; then
    printf 'symlink\n'
    return
  fi
  ancestor=$parent
  while [[ ! -e $ancestor ]]; do
    ancestor=${ancestor%/*}
    ancestor=${ancestor:-/}
  done
  if ! system_trusted_tree "$ancestor"; then
    printf 'owner\n'
    return
  fi
  if [[ ! -e $path ]]; then
    printf 'missing\n'
    return
  fi
  if [[ ! -d $path ]]; then
    printf 'nested\n'
    return
  fi
  if [[ $home != true ]] && ! findmnt --noheadings --mountpoint "$path" >/dev/null 2>&1; then
    printf 'unmounted\n'
  fi
  return 0
}

share_path_message() {
  case $1 in
    chars) tool_text 'refusing characters in shared path' ;;
    nested|unmounted) tool_text 'share a mounted disk or your whole home folder' ;;
    owner) tool_text 'unsafe owner or permissions on shared path' ;;
    symlink) tool_text 'refusing a path through a symlink: %1' "$2" ;;
    missing) tool_text 'not a folder: %1' "$2" ;;
  esac
}
