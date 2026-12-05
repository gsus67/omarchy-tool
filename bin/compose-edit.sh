#!/bin/bash

# Sets what gfa-tool adds to Omarchy's Windows VM compose. Run as root
# through pkexec by gfa-tool and by uninstall.sh. The "# omarchy-tool"
# markers keep their old name so rows written by older versions still match.
#
#   compose-edit.sh [--share FOLDER]... [--usb VVVV:PPPP]... [--usb-bus live]
#
#   --share  up to 2 mounted disks or whole home directories. The first
#            becomes \\host.lan\Data2 and the second
#            \\host.lan\Data3 in Windows (dockurr/windows serves /shared2 and
#            /shared3 next to Omarchy's /shared).
#   --usb    up to 4 USB devices handed to Windows while the VM runs: a
#            "-device usb-host" in ARGUMENTS plus /dev/bus/usb in devices, as
#            dockurr/windows documents for USB passthrough.
#   --usb-bus live  only USB access, so devices can be handed to the running VM
#            on demand (usb-live.sh) without any being taken at boot. It is a
#            live bind of /dev/bus/usb plus a cgroup rule for USB devices
#            (char major 189), not a `devices:` copy: QEMU resets a device it
#            takes and it comes back under a new number, which a copy made at
#            container start would not have.
#
# No options removes all of it. Only our own pieces are ever touched: the
# /shared2 and /shared3 binds, the usb-host devices in ARGUMENTS and lines
# ending in "# omarchy-tool". Everything else is copied as is.

set -euo pipefail
if ((EUID == 0)); then
  [[ ${BASH_SOURCE[0]} == /usr/local/lib/omarchy-tool/compose-edit.sh ]] || exit 1
  export PATH=/usr/bin:/usr/sbin
  unset CDPATH
fi
helper_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=bin/localize.sh
source "$helper_dir/localize.sh"
# shellcheck source=bin/system-trust.sh
source "$helper_dir/system-trust.sh"
# shellcheck source=bin/windows-vm-paths.sh
source "$helper_dir/windows-vm-paths.sh"
# shellcheck source=bin/share-paths.sh
source "$helper_dir/share-paths.sh"
if ((EUID == 0)); then
  export LC_ALL=C.UTF-8
fi

fail() {
  printf 'compose-edit: %s\n' "$(tool_text "$*")" >&2
  exit 1
}

windows_vm_paths
if windows_vm_exists "$WINDOWS_VM_COMPOSE"; then
  vm_owner=$(windows_vm_trusted_owner) || fail 'Permisos inseguros en los archivos de la VM.'
  if [[ $vm_owner != "${PKEXEC_UID:-$EUID}" ]]; then
    (($# == 0)) && exit 0
    fail 'Esta VM pertenece a otro usuario.'
  fi
fi
compose=$(windows_compose_path) || fail 'Hay dos configuraciones de Windows. Desinstala una antes de continuar.'
if [[ $compose == "$WINDOWS_VM_COMPOSE" ]] && windows_vm_exists "$compose"; then
  [[ -f $compose ]] && system_trusted "$compose" &&
    [[ $(stat -c %a -- "$compose") == 600 ]] ||
    fail 'Permisos inseguros en los archivos de la VM.'
fi

share_row='^[[:space:]]*-[[:space:]]*"?[^[:space:]].*:/shared[23]"?[[:space:]]*$| # omarchy-tool share$'
usb_row='# omarchy-tool[[:space:]]*$'
usb_args_row='^[[:space:]]*ARGUMENTS:[[:space:]]*".*"[[:space:]]*$'
usb_device=' -device usb-host,(id=omt[0-9a-f]+,)?vendorid=0x[0-9a-f]{4},productid=0x[0-9a-f]{4}'
option_count=$#

shares=()
usbs=()
usb_bus=false
while (($#)); do
  case $1 in
    --share)
      (($# >= 2)) || fail "--share needs a folder"
      folder=$2
      reason=$(share_path_reason "$folder")
      [[ -z $reason ]] || fail "$(share_path_message "$reason" "$folder")"
      shares+=("$folder")
      shift 2
      ;;
    --usb)
      (($# >= 2)) || fail "--usb needs a device id"
      [[ $2 =~ ^[0-9a-f]{4}:[0-9a-f]{4}$ ]] || fail "$(tool_text 'refusing device id: %1' "$2")"
      usbs+=("$2")
      shift 2
      ;;
    --usb-bus)
      # "live" since v0.0.25; "on" (v0.0.14-v0.0.24) means the same now.
      [[ ${2:-} == live || ${2:-} == on ]] || fail "--usb-bus takes: live"
      usb_bus=true
      shift 2
      ;;
    *) fail "$(tool_text 'unknown option: %1' "$1")" ;;
  esac
done
((${#shares[@]} <= 2)) || fail "at most two folders"
((${#usbs[@]} <= 4)) || fail "at most four USB devices"

if ((EUID == 0)); then
  [[ -e $compose || -L $compose ]] || exit 0
  system_trusted_tree "${compose%/*}" || fail 'Unsafe Windows Compose permissions.'
  [[ -f $compose && ! -L $compose ]] || fail 'Unsafe Windows Compose permissions.'
fi
[[ -f $compose && ! -L $compose ]] || exit 0
if ((option_count == 0)); then
  # Keep the parent validation above so the file cannot be swapped during
  # the read. A foreign layout requires no write or file-permission check.
  owned=$(awk -v share="$share_row" -v usb="$usb_row" -v args="$usb_args_row" -v device="$usb_device" '
    $0 ~ share || $0 ~ usb || ($0 ~ args && $0 ~ device) { print "owned"; exit }
  ' "$compose") || exit 1
  [[ -n $owned ]] || exit 0
fi
if ((EUID == 0)) && ! system_trusted "$compose"; then fail 'Unsafe Windows Compose permissions.'; fi
[[ $(grep -c '^[[:space:]]*-[[:space:]]*[^[:space:]].*:/shared$' "$compose") == 1 ]] ||
  fail "unexpected compose layout (/shared)"
((${#usbs[@]})) && usb_bus=true
if [[ $usb_bus == true ]]; then
  [[ $(grep -c '^    volumes:[[:space:]]*$' "$compose") == 1 ]] ||
    fail "unexpected compose layout (volumes)"
fi
if ((${#usbs[@]})); then
  [[ $(grep -c '^[[:space:]]*ARGUMENTS:[[:space:]]*".*"[[:space:]]*$' "$compose") == 1 ]] ||
    fail "unexpected compose layout (ARGUMENTS)"
  [[ $(grep -c '^[[:space:]]*-[[:space:]]*/dev/net/tun[[:space:]]*$' "$compose") == 1 ]] ||
    fail "unexpected compose layout (devices)"
fi

share_rows=''
index=2
for folder in "${shares[@]+"${shares[@]}"}"; do
  if [[ $compose == "$WINDOWS_VM_COMPOSE" ]]; then
    printf -v row '      - type: bind # omarchy-tool share\n        source: "%s" # omarchy-tool share\n        target: /shared%s # omarchy-tool share\n        bind: # omarchy-tool share\n          create_host_path: false # omarchy-tool share\n' "$folder" "$index"
    share_rows+=$row
  else
    share_rows+="      - \"$folder:/shared$index\""$'\n'
  fi
  index=$((index + 1))
done
share_rows=${share_rows%$'\n'}

usb_args=''
for id in "${usbs[@]+"${usbs[@]}"}"; do
  # The id lets usb-live.sh hand the device back while Windows runs.
  usb_args+=" -device usb-host,id=omt${id%:*}${id#*:},vendorid=0x${id%:*},productid=0x${id#*:}"
done

scratch=$(mktemp -d -- "${compose%/*}/.omarchy-tool.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
tmp="$scratch/compose.yml"
(umask 077; : >"$tmp")
awk -v shares="$share_rows" -v usb_args="$usb_args" -v usb_bus="$usb_bus" \
  -v share="$share_row" -v usb="$usb_row" -v args="$usb_args_row" -v device="$usb_device" '
  # Ours from an earlier run: dropped, then written again below if wanted.
  $0 ~ share || $0 ~ usb { next }
  /^    volumes:[[:space:]]*$/ && usb_bus == "true" {
    print "    device_cgroup_rules: # omarchy-tool"
    print "      - \"c 189:* rwm\" # omarchy-tool"
    print
    print "      - /dev/bus/usb:/dev/bus/usb # omarchy-tool"
    next
  }
  $0 ~ args {
    gsub(device, "")
    if (usb_args != "") sub(/"[[:space:]]*$/, usb_args "\"")
    print
    next
  }
  { print }
  /^[[:space:]]*-[[:space:]]*[^[:space:]].*:\/shared$/ && shares != "" { print shares }
' "$compose" >"$tmp"

cmp -s -- "$tmp" "$compose" && exit 0
chmod --reference="$compose" -- "$tmp"
if ((EUID == 0)); then
  chown --reference="$compose" -- "$tmp"
fi
mv -fT -- "$tmp" "$compose"
