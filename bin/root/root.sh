#!/bin/bash
# Only the protected dispatcher and the trusted package bootstrap are entry
# points for root. No path to a user helper is taken from the environment.
set -euo pipefail
if ((EUID == 0)); then
  export PATH=/usr/bin:/usr/sbin HOME=/root
  unset CDPATH BASH_ENV ENV XDG_CONFIG_HOME DOCKER_CONFIG DOCKER_CONTEXT DOCKER_HOST
fi

root_fail() {
  printf 'omarchy-tool: %s\n' "$1" >&2
  exit 1
}

root_dir=${BASH_SOURCE[0]%/*}
sys=/usr/local/lib/omarchy-tool
package=/usr/share/omarchy-tool
if ((EUID != 0)); then
  [[ -v OMARCHY_TOOL_PRIV && -n ${OMARCHY_TOOL_SYSTEM_DIR:-} ]] || root_fail 'Administrator permission required.'
  sys=$OMARCHY_TOOL_SYSTEM_DIR
  package=${root_dir%/bin/root}
fi

# Verify the trust library before loading it, using only absolute commands.
case $root_dir in
  "$sys") trust="$root_dir/system-trust.sh" ;;
  "$package/bin/root") trust="$package/bin/system-trust.sh" ;;
  *) root_fail 'Refusing a dispatcher outside the protected system or package tree.' ;;
esac

if ((EUID == 0)); then
  for path in "$trust" "${BASH_SOURCE[0]}"; do
    [[ -f $path && $(/usr/bin/realpath -e -- "$path") == "$path" ]] ||
      root_fail 'Invalid system helper path.'
    while :; do
      read -r owner mode < <(/usr/bin/stat -c '%u %a' -- "$path")
      if [[ $owner != 0 ]] || (( (8#$mode & 022) != 0 )); then
        root_fail 'Untrusted system helper path.'
      fi
      [[ $path == / ]] && break
      path=${path%/*}
      path=${path:-/}
    done
  done
fi
# shellcheck source=bin/system-trust.sh
source "$trust"
if ! system_trusted_tree "$root_dir" || ! system_trusted "${BASH_SOURCE[0]}" || ! system_trusted "$trust"; then
  root_fail 'Untrusted system helper path.'
fi

if [[ $root_dir != "$sys" ]]; then
  for path in "$package/.packaged" "$package/manifest.json" "$root_dir/files.sh" "$root_dir/install.sh"; do
    if [[ ! -f $path ]] || ! system_trusted "$path"; then
      root_fail 'Untrusted package file.'
    fi
  done
  # shellcheck source=bin/root/files.sh
  source "$root_dir/files.sh"
  for file in "${system_sources[@]}"; do
    path="$package/$file"
    if [[ ! -f $path ]] || ! system_trusted_tree "${path%/*}" || ! system_trusted "$path"; then
      root_fail 'Untrusted package helper.'
    fi
  done
  # shellcheck source=bin/root/install.sh
  source "$root_dir/install.sh"
  version=$(jq -er '.version | strings | select(test("^[a-zA-Z0-9._+-]+$"))' "$package/manifest.json")
  system_trusted_tree "${sys%/*}" || root_fail 'Untrusted system helper parent.'
  (
    system_lock "$sys" || root_fail 'Could not lock the protected system helpers.'
    root_install_tree "$sys" "$package" "$version"
  )
  exec /usr/bin/bash "$sys/root.sh" "$@"
fi

system_lock "$sys" || root_fail 'Could not lock the protected system helpers.'
system_trusted_tree "$sys" || root_fail 'Untrusted system helper directory.'
for path in "$sys"/* "$sys"/.[!.]* "$sys"/..?*; do
  [[ -e $path || -L $path ]] || continue
  if [[ ! -f $path ]] || ! system_trusted "$path"; then
    root_fail 'Untrusted system helper file.'
  fi
done

root_helper() {
  local helper=$1
  shift
  [[ -f $sys/$helper ]] || root_fail 'Missing system helper file.'
  /usr/bin/bash "$sys/$helper" "$@"
}

action=${1:-}
(($#)) && shift
case $action in
  compose-edit) helper=compose-edit.sh ;;
  webhid) helper=udev-webhid.sh ;;
  usb-live) helper=usb-live.sh ;;
  exe-icons) helper=exe-icons.sh ;;
  proton-package) helper=exe-proton.sh ;;
  reinstall) (($# == 0)); exit ;;
  uninstall)
    icons=() proton=false
    for flag in "$@"; do
      case $flag in
        --owned-icoutils) icons=(--owned) ;;
        --owned-umu) proton=true ;;
        *) root_fail 'Invalid uninstall option.' ;;
      esac
    done
    root_helper compose-edit.sh
    root_helper udev-webhid.sh
    root_helper exe-icons.sh remove "${icons[@]}"
    if [[ $proton == true ]]; then
      root_helper exe-proton.sh remove --owned
    fi
    rm -rf -- "$sys"
    exit
    ;;
  *) root_fail 'Invalid system helper action.' ;;
esac
[[ -f $sys/$helper ]] || root_fail 'Missing system helper file.'
exec /usr/bin/bash "$sys/$helper" "$@"
