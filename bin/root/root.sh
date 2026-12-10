#!/bin/bash
# Only the protected dispatcher and the trusted package bootstrap are entry
# points for root. No path to a user helper is taken from the environment.
set -euo pipefail
if ((EUID == 0)); then
  export PATH=/usr/bin:/usr/sbin HOME=/root
  unset CDPATH BASH_ENV ENV XDG_CONFIG_HOME DOCKER_CONFIG DOCKER_CONTEXT DOCKER_HOST OMARCHY_TOOL_USB_CONTAINER
fi

root_fail() {
  printf 'gfa-tool: %s\n' "$1" >&2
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

root_localized_fail() {
  # shellcheck source=bin/localize.sh
  source "$sys/localize.sh"
  root_fail "$(tool_text "$1")"
}

if [[ ${1:-} == --source-sha256 ]]; then
  expected_source=${2:-}
  actual_source=$(/usr/bin/sha256sum <"$sys/SOURCE")
  if [[ ${actual_source%% *} != "$expected_source" ]]; then
    root_localized_fail 'Los ayudantes protegidos cambiaron. Vuelve a intentar la operación.'
  fi
  if ! (cd -- "$sys" && tail -n +2 -- SOURCE | /usr/bin/sha256sum --check --strict --status); then
    root_localized_fail 'Los ayudantes cambiaron sin cambiar de versión. Para reinstalarlos manualmente, ejecuta gfa-tool system-helpers reinstall.'
  fi
  shift 2
fi

action=${1:-}
(($#)) && shift
case $action in
  compose-edit) helper=compose-edit.sh ;;
  windows-vm) helper=windows-vm.sh ;;
  webhid) helper=udev-webhid.sh ;;
  usb-live) helper=usb-live.sh ;;
  exe-icons) helper=exe-icons.sh ;;
  proton-package) helper=exe-proton.sh ;;
  ssh-port) helper=ssh-port.sh ;;
  reinstall) (($# == 0)); exit ;;
  uninstall)
    icons=() proton=() vm_data="" keep_helpers=false
    for flag in "$@"; do
      case $flag in
        --owned-icoutils) icons=(--owned) ;;
        --owned-umu) proton+=(--owned) ;;
        --owned-library=*) proton+=("--library=${flag#*=}") ;;
        --vm-keep-data) vm_data=--keep-data ;;
        --vm-delete-data) vm_data=--delete-data ;;
        *) root_fail 'Invalid uninstall option.' ;;
      esac
    done
    # An uninstall from another desktop account must leave the VM's protected
    # dispatcher in place so its owner can still manage it.
    # shellcheck source=bin/windows-vm-paths.sh
    source "$sys/windows-vm-paths.sh"
    windows_vm_paths
    if windows_vm_exists "$WINDOWS_VM_COMPOSE" || windows_vm_exists "$WINDOWS_VM_DIR/storage"; then
      vm_owner=$(windows_vm_trusted_owner) || root_localized_fail 'Permisos inseguros en los archivos de la VM.'
      if [[ $vm_owner != "${PKEXEC_UID:-$EUID}" ]]; then keep_helpers=true; fi
    fi
    if [[ -n $vm_data ]]; then
      root_helper windows-vm.sh remove "$vm_data"
    else
      root_helper compose-edit.sh
    fi
    root_helper udev-webhid.sh
    # Takes back the SSH port only if the ssh-port module opened it. A
    # failure (a stopped firewall) warns and lets the uninstall go on.
    if ! root_helper ssh-port.sh close; then
      # shellcheck source=bin/localize.sh
      source "$sys/localize.sh"
      printf 'gfa-tool: %s\n' "$(tool_text 'No se pudo cerrar el puerto SSH. Quita a mano su regla del cortafuegos y para sshd si no lo usas.')" >&2
    fi
    root_helper exe-icons.sh remove "${icons[@]}"
    if ((${#proton[@]} > 0)); then
      root_helper exe-proton.sh remove "${proton[@]}"
    fi
    if [[ $keep_helpers == false ]]; then rm -rf -- "$sys"; fi
    exit
    ;;
  *) root_fail 'Invalid system helper action.' ;;
esac
[[ -f $sys/$helper ]] || root_fail 'Missing system helper file.'
exec /usr/bin/bash "$sys/$helper" "$@"
