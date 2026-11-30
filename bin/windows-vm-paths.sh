# shellcheck shell=bash
# The dispatcher and its callers use the same two Compose paths. Overrides
# exist only for unprivileged fixtures.
windows_vm_paths() {
  OMARCHY_COMPOSE=/var/lib/omarchy/windows/docker-compose.yml
  WINDOWS_VM_DIR=/var/lib/omarchy-tool/windows
  if ((EUID != 0)); then
    OMARCHY_COMPOSE=${OMARCHY_TOOL_COMPOSE:-$OMARCHY_COMPOSE}
    if [[ -v OMARCHY_TOOL_PRIV ]]; then
      WINDOWS_VM_DIR=${OMARCHY_TOOL_VM_DIR:-$WINDOWS_VM_DIR}
    fi
  fi
  WINDOWS_VM_COMPOSE="$WINDOWS_VM_DIR/docker-compose.yml"
}

windows_vm_exists() {
  [[ -e $1 || -L $1 ]]
}

windows_vm_trusted_owner() {
  local owner="$WINDOWS_VM_DIR/owner" uid
  system_trusted_tree "$WINDOWS_VM_DIR" && [[ -f $owner ]] && system_trusted "$owner" || return 1
  uid=$(<"$owner")
  [[ $uid =~ ^[1-9][0-9]*$ ]] || return 1
  printf '%s\n' "$uid"
}

windows_vm_disk_retained() {
  [[ -d $WINDOWS_VM_DIR/storage && -f $WINDOWS_VM_DIR/retained-disk && ! -L $WINDOWS_VM_DIR/retained-disk ]]
}

# QEMU of the running Dockur Windows VM, if any.
windows_vm_qemu_pid() {
  if ((EUID != 0)) && [[ -v OMARCHY_TOOL_VM_PID ]]; then
    printf '%s\n' "$OMARCHY_TOOL_VM_PID"
    return
  fi
  pgrep -f '^qemu-system-x86_64 .*monitor unix:/run/shm/monitor.sock' | head -n1
}

windows_vm_qemu_started() {
  local pid=$1 started
  if ((EUID != 0)) && [[ -v OMARCHY_TOOL_VM_STARTED ]]; then
    printf '%s\n' "$OMARCHY_TOOL_VM_STARTED"
    return
  fi
  started=$(LC_ALL=C ps -o lstart= -p "$pid" 2>/dev/null) && [[ -n $started ]] &&
    LC_ALL=C date -d "$started" +%s 2>/dev/null || printf '0\n'
}

windows_vm_run_id() {
  local pid started
  pid=$(windows_vm_qemu_pid) && [[ $pid =~ ^[1-9][0-9]*$ ]] || return 1
  started=$(windows_vm_qemu_started "$pid")
  [[ $started =~ ^[1-9][0-9]*$ ]] || return 1
  printf '%s:%s\n' "$pid" "$started"
}

windows_vm_icon_path() {
  printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps/omarchy-tool-windows.svg"
}

windows_compose_path() {
  if windows_vm_exists "$OMARCHY_COMPOSE"; then
    windows_vm_exists "$WINDOWS_VM_COMPOSE" && return 1
    printf '%s\n' "$OMARCHY_COMPOSE"
  else
    printf '%s\n' "$WINDOWS_VM_COMPOSE"
  fi
}

windows_shared_path() {
  if [[ -n ${OMARCHY_TOOL_WINDOWS_SHARED:-} ]]; then
    printf '%s\n' "$OMARCHY_TOOL_WINDOWS_SHARED"
  elif [[ $1 == "$WINDOWS_VM_COMPOSE" ]]; then
    printf '%s/users/%s/shared\n' "$WINDOWS_VM_DIR" "$EUID"
  else
    printf '%s/Windows\n' "$HOME"
  fi
}

windows_vm_extra_shares() {
  sed -n -E 's/^        source: "(.*)" # omarchy-tool share$/\1/p' -- "$1"
}

windows_vm_clear_certificate() {
  ((EUID != 0)) || return 1
  local config=${XDG_CONFIG_HOME:-$HOME/.config}
  # FreeRDP 3 stores each server pin in its own PEM file.
  if python3 -I - "$config" "$HOME" 2>/dev/null <<'PY'
import os
from pathlib import Path
import stat
import sys

config = Path.cwd() / sys.argv[1]
if ".." in config.parts:
    sys.exit(1)
resolved = config.resolve()
if resolved != config:
    home = Path(sys.argv[2]).resolve(strict=True)
    if not resolved.is_relative_to(home) or home.stat().st_uid != os.getuid():
        sys.exit(1)
# Open the canonical path from pinned descriptors, refusing any replacement
# symlinks and any symlink in FreeRDP's own directories.
directory = resolved / "freerdp" / "server"
flags = os.O_PATH | os.O_DIRECTORY | os.O_NOFOLLOW
fd = os.open("/", flags)
try:
    for part in directory.parts[1:]:
        child = os.open(part, flags, dir_fd=fd)
        os.close(fd)
        fd = child
    pin = "127.0.0.1_3389.pem"
    entry = os.stat(pin, dir_fd=fd, follow_symlinks=False)
    if stat.S_ISREG(entry.st_mode) and entry.st_uid == os.getuid():
        os.unlink(pin, dir_fd=fd)
except FileNotFoundError:
    pass
finally:
    os.close(fd)
PY
  then
    return 0
  fi
  printf 'omarchy-tool: %s\n' "$(tool_text 'No se pudo borrar el certificado RDP local de la VM.')" >&2
  return 1
}

# Credential writes and VM install/removal must not cross while a keyring
# prompt has released the global mutation lock. Never wait here with fd 8 held.
windows_vm_keyring_lock() {
  local lock="$1/windows-vm-keyring.lock"
  (umask 077; : >>"$lock") && exec {keyring_fd}<"$lock" || return 1
  flock -n "$keyring_fd" && return 0
  exec {keyring_fd}<&-
  return 1
}

windows_vm_cancel_child() {
  trap '' HUP INT TERM
  if [[ -n $vm_child ]]; then
    kill -TERM "$vm_child" 2>/dev/null || :
    wait "$vm_child" 2>/dev/null || :
  fi
}

windows_vm_wait_child() {
  local status=0
  wait "$vm_child" || status=$?
  vm_child=''
  return "$status"
}

windows_vm_secret_command() {
  exec timeout --kill-after=2 120 secret-tool "$@" 8>&- 2>/dev/null
}

windows_vm_secret_run() {
  windows_vm_secret_command "$@" <&0 >/dev/null &
  vm_child=$!
  windows_vm_wait_child
}

windows_vm_clear_secret() {
  local marker="$1/windows-vm.secret-stored" vm_child='' status=0
  [[ -f $marker ]] || return 0
  # The caller holds the separate keyring lock through marker cleanup.
  flock -u 8 || return 1
  trap 'windows_vm_cancel_child; exit 129' HUP
  trap 'windows_vm_cancel_child; exit 130' INT
  trap 'windows_vm_cancel_child; exit 143' TERM
  windows_vm_secret_run clear service omarchy-tool-windows </dev/null || status=$?
  trap - HUP INT TERM
  flock 8 && ((status == 0)) && rm -f -- "$marker"
}
