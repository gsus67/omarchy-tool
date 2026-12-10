#!/bin/bash
set -euo pipefail
repo=$(cd -- "${BASH_SOURCE[0]%/*}/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# shellcheck source=tests/command-guards.sh
source "$repo/tests/command-guards.sh"
test_guard_init "$work"
trap 'test_guard_cleanup "$?" "$work"' EXIT
umask 022
export HOME="$work/home" XDG_RUNTIME_DIR="$work/run" LC_ALL=C.UTF-8
export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus" OMARCHY_TOOL_VM_PID=""
export OMARCHY_TOOL_CONFIG_DIR="$work/config" OMARCHY_TOOL_APPLICATIONS_DIR="$work/apps"
export OMARCHY_TOOL_UDEV_RULES="$work/rules" OMARCHY_TOOL_EXE_BIN_DIR="$work/system-bin"
export OMARCHY_TOOL_HYPR_DIR="$work/hypr" OMARCHY_TOOL_PACKAGE_DIR="$work/no-package"
export OMARCHY_TOOL_THUMBNAILERS_DIR="$work/thumbnailers" OMARCHY_TOOL_SHELL_JSON="$work/shell.json"
export OMARCHY_TOOL_PLUGINS_DIR="$work/plugins" OMARCHY_TOOL_MENU_FILE="$work/menu"
unset OMARCHY_TOOL_WINDOWS_SHARED
export OMARCHY_TOOL_STATE_DIR="$work/state" OMARCHY_TOOL_SYSTEM_DIR="$work/system"
export OMARCHY_TOOL_VM_DIR="$work/var/windows" OMARCHY_TOOL_COMPOSE="$work/omarchy.yml"
export OMARCHY_TOOL_VM_KVM="$work/kvm" OMARCHY_TOOL_OMARCHY="$work/no-omarchy"
export OMARCHY_TOOL_VM_SYSTEMD="$work/systemd" OMARCHY_TOOL_VM_RUN="$work/firewall-run"
export OMARCHY_TOOL_TEST_PRIV_LOG="$work/priv" OMARCHY_TOOL_TRUSTED_UID="$EUID"
export VM_TEST_WORK="$work"
mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$work/bin" "$OMARCHY_TOOL_VM_SYSTEMD"
chmod 700 "$XDG_RUNTIME_DIR"
touch "$OMARCHY_TOOL_VM_KVM"
: >"$work/priv"
export PATH="$work/bin:$PATH"

cat >"$work/bin/pkexec" <<'FAKE'
#!/bin/bash
set -eu
[[ $1 == /usr/bin/bash ]]
case $2 in
  -s) [[ $3 == -- && $4 == install ]] ;;
  "$OMARCHY_TOOL_SYSTEM_DIR/root.sh"|"$VM_TEST_WORK/checkout/bin/root/root.sh") ;;
  *) exit 77 ;;
esac
if [[ ${VM_TEST_SWAP_SOURCE:-0} == 1 ]]; then
  sed -i '1c 0.0.44' "$OMARCHY_TOOL_SYSTEM_DIR/SOURCE"
fi
if [[ ${VM_TEST_AUTH_RECOVERY:-0} == 1 && ${5:-} == windows-vm && ${6:-} == write-compose ]]; then
  printf 'write-compose\n' >>"$VM_TEST_WORK/auth"
  if [[ ! -f $VM_TEST_WORK/agent ]]; then
    printf '%s\n' 'Error executing command as another user: No authentication agent found.' >&2
    exit 127
  fi
fi
if [[ ${VM_TEST_CANCEL_STOP:-0} == 1 && ${5:-} == windows-vm && ${6:-} == down ]]; then
  exit 126
fi
if [[ ${VM_TEST_RDP_DURING_STOP:-0} == 1 && ${5:-} == windows-vm && ${6:-} == down ]]; then
  touch "$VM_TEST_WORK/other-rdp"
fi
if [[ ${5:-} == windows-vm && ${6:-} == down && ${7:-} == --after-rdp ]]; then
  case ${VM_TEST_RUN_DURING_STOP:-} in
    gone) rm -f -- "$VM_TEST_WORK/qemu-run" "$VM_TEST_WORK/container" ;;
    replaced) printf '23456\n' >"$VM_TEST_WORK/qemu-run" ;;
  esac
fi
if [[ ${VM_TEST_NOISY_START:-0} == 1 && ${3:-} == -- && ${4:-} == install ]]; then
  printf 'Helper refreshed\n'
fi
printf '%s\n' "$*" >>"$VM_TEST_WORK/argv"
exec "$@"
FAKE
cat >"$work/bin/pacman" <<'FAKE'
#!/bin/bash
set -eu
case $1 in
  -Q) [[ ${VM_TEST_PREINSTALLED:-0} == 1 || -f $VM_TEST_WORK/packages ]] ;;
  -S) [[ $* == '-S --needed --noconfirm docker docker-compose freerdp nftables' ]] && touch "$VM_TEST_WORK/packages" ;;
  -R) [[ $* == '-R --noconfirm docker docker-compose freerdp nftables' ]] && rm "$VM_TEST_WORK/packages" ;;
  *) exit 77 ;;
esac
FAKE
cat >"$work/bin/df" <<'FAKE'
#!/bin/bash
printf 'Avail\n%d\n' "$((${VM_TEST_FREE_GIB:-100} * 1024 ** 3))"
FAKE
cat >"$work/bin/setfacl" <<'FAKE'
#!/bin/bash
[[ $1 == -m && $2 == "u:$EUID:--x" ]] && exec /usr/bin/setfacl "$@"
FAKE
cat >"$work/bin/systemctl" <<'FAKE'
#!/bin/bash
set -eu
case $* in
  '--user start hyprpolkitagent.service')
    printf 'start agent\n' >>"$VM_TEST_WORK/auth"
    touch "$VM_TEST_WORK/agent" ;;
  'enable --now docker.socket'|'daemon-reload') ;;
  'enable --quiet omarchy-tool-windows-firewall.service')
    grep -Fxq 'ExecStart=/usr/bin/bash /usr/local/lib/omarchy-tool/root.sh windows-vm firewall-boot' \
      "$OMARCHY_TOOL_VM_SYSTEMD/omarchy-tool-windows-firewall.service"
    touch "$VM_TEST_WORK/firewall-enabled" ;;
  'disable --quiet omarchy-tool-windows-firewall.service') rm -f -- "$VM_TEST_WORK/firewall-enabled" ;;
  *) exit 77 ;;
esac
FAKE
cat >"$work/bin/nft" <<'FAKE'
#!/bin/bash
set -eu
case $* in
  '--file -')
    rules=$(cat)
    if [[ $rules == 'destroy table inet omarchy_tool_windows' ]]; then
      [[ ! -e $VM_TEST_WORK/container && ! -e $OMARCHY_TOOL_VM_RUN/ready ]]
      rm -f -- "$VM_TEST_WORK/firewall-table"
    else
      [[ ${VM_TEST_NFT_FAIL:-} != apply ]]
      grep -Fxq 'destroy table inet omarchy_tool_windows' <<<"$rules"
      grep -Fq 'hook output priority raw' <<<"$rules"
      grep -Fq 'hook forward' <<<"$rules"
      grep -Fq 'hook prerouting priority raw' <<<"$rules"
      grep -Fq 'fib daddr type local tcp dport 8006 jump owner_only' <<<"$rules"
      grep -Fxq '    iifname != "lo" fib daddr type local tcp dport 8006 drop' <<<"$rules"
      grep -Fq 'oifname "ot-windows" tcp dport { 5900, 8006 } jump owner_only' <<<"$rules"
      grep -Fxq '    oifname "ot-windows" tcp dport { 5900, 8006 } drop' <<<"$rules"
      grep -Fxq "    meta skuid { 0, ${VM_TEST_FIREWALL_UID:-$EUID} } return" <<<"$rules"
      grep -Fxq '    drop' <<<"$rules"
      printf '%s\n' "$rules" >"$VM_TEST_WORK/firewall-table"
    fi ;;
  'list table inet omarchy_tool_windows')
    [[ ${VM_TEST_NFT_FAIL:-} != verify ]]
    cat "$VM_TEST_WORK/firewall-table" ;;
  *) exit 77 ;;
esac
FAKE
cat >"$work/bin/docker" <<'FAKE'
#!/bin/bash
set -eu
printf '%s\n' "$*" >>"$VM_TEST_WORK/argv"
container_id=ab12ab12ab12ab12ab12ab12ab12ab12ab12ab12ab12ab12ab12ab12ab12ab12
case $1 in
  container) [[ $2 == ls ]] && { [[ ! -f $VM_TEST_WORK/container ]] || cat "$VM_TEST_WORK/container"; } ;;
  inspect)
    [[ $2 == --format ]]
    case $3 in
      '{{.Id}} {{index .Config.Labels "com.docker.compose.project"}} {{index .Config.Labels "com.docker.compose.project.working_dir"}}')
        [[ $# == 5 && $4 == -- && $5 == omarchy-windows ]]
        printf '%s omarchy-tool-windows %s\n' "$container_id" "$OMARCHY_TOOL_VM_DIR" ;;
      '{{.State.Pid}}')
        [[ $# == 4 && $4 == "$container_id" ]]
        touch "$VM_TEST_WORK/usb-inspected"
        printf '0\n' ;;
      *) exit 77 ;;
    esac ;;
  *) exit 77 ;;
esac
FAKE
cat >"$work/bin/docker-compose" <<'FAKE'
#!/bin/bash
set -eu
[[ $1 == --project-directory && $2 == "$OMARCHY_TOOL_VM_DIR" && $3 == --project-name &&
   $4 == omarchy-tool-windows && $5 == --file && $6 == "$OMARCHY_TOOL_VM_DIR/docker-compose.yml" ]]
printf '%s\n' "$*" >>"$VM_TEST_WORK/argv"
[[ $7 == --env-file && $8 == /dev/null ]]
case $9 in
  up)
    if [[ ${VM_TEST_NOISY_START:-0} == 1 ]]; then printf 'Container starting\n'; fi
    [[ -f $VM_TEST_WORK/firewall-enabled && -f $VM_TEST_WORK/firewall-table && -f $OMARCHY_TOOL_VM_RUN/ready ]]
    grep -Fxq '    restart: "no"' "$6"
    grep -Fxq '      com.docker.network.bridge.name: ot-windows' "$6"
    grep -Fxq '          create_host_path: false' "$6"
    [[ $(awk '/^    ports:$/ { ports = 1; next } ports && /^    [^ ]/ { exit } ports { print }' "$6") == \
       $'      - "127.0.0.1:8006:8006"\n      - "127.0.0.1:3389:3389/tcp"\n      - "127.0.0.1:3389:3389/udp"' ]]
    if [[ -n ${VM_TEST_EMPTY_ON_UP:-} ]]; then
      unlink -- "$VM_TEST_EMPTY_ON_UP/keep"
      bash -e "$VM_TEST_WORK/console-gate"
    fi
    printf 'omarchy-tool-windows:%s\n' "$OMARCHY_TOOL_VM_DIR" >"$VM_TEST_WORK/container" ;;
  down) rm -f "$VM_TEST_WORK/container" ;;
  stop) touch "$VM_TEST_WORK/stopped" ;;
  *) exit 77 ;;
esac
FAKE
cat >"$work/bin/findmnt" <<'FAKE'
#!/bin/bash
if [[ $# == 3 && $1 == --noheadings && $2 == --mountpoint && $3 == "$VM_TEST_WORK"/mnt/* ]]; then
  [[ -d $3 ]]
else
  exec /usr/bin/findmnt "$@"
fi
FAKE
cat >"$work/bin/gio" <<'FAKE'
#!/bin/bash
[[ $# == 2 && $1 == open && $2 == 'http://127.0.0.1:8006/?resize=scale' ]] || exit 77
printf '%s\n' "$2" >>"$VM_TEST_WORK/browser"
exit "${VM_TEST_BROWSER_RC:-0}"
FAKE
cat >"$work/bin/notify-send" <<'FAKE'
#!/bin/bash
printf '%s\n' "${@: -1}" >>"$VM_TEST_WORK/notices"
FAKE
cat >"$work/bin/busctl" <<'FAKE'
#!/bin/bash
case $* in
  '--user --full --no-legend --no-pager list')
    case ${VM_TEST_SECRET_SERVICE:-absent} in
      active) printf '%s\n' 'org.freedesktop.secrets 123 gnome-keyring-d gsus :1.3 - - -' ;;
      activatable) printf '%s\n' 'org.freedesktop.secrets - - - (activatable) - - -' ;;
      absent) printf '%s\n' 'org.freedesktop.secrets.Other - - - (activatable) - - -' ;;
    esac ;;
  '--user --json=short call org.freedesktop.secrets /org/freedesktop/secrets org.freedesktop.Secret.Service SearchItems a{ss} 1 service omarchy-tool-windows')
    printf '%s\n' '{"type":"aoao","data":[[],["/org/freedesktop/secrets/item/1"]]}' ;;
  '--user --json=short get-property org.freedesktop.secrets /org/freedesktop/secrets/item/1 org.freedesktop.Secret.Item Attributes')
    printf '%s\n' '{"type":"a{ss}","data":{"service":"omarchy-tool-windows","account":"Tester"}}' ;;
  *) exit 1 ;;
esac
FAKE
cat >"$work/bin/ss" <<'FAKE'
#!/bin/bash
[[ $* == '-Hnt state established ( dst 127.0.0.1 and dport = :3389 )' ]] || exit 77
if [[ -f $VM_TEST_WORK/other-rdp ]]; then VM_TEST_OTHER_RDP=active; fi
case ${VM_TEST_OTHER_RDP:-} in
  active) printf '%s\n' '0 0 127.0.0.1:49152 127.0.0.1:3389' ;;
  error) exit 1 ;;
esac
FAKE
cat >"$work/bin/timeout" <<'FAKE'
#!/bin/bash
args=("$@")
while [[ ${1:-} == -* ]]; do
  case $1 in -k|--kill-after) shift ;; esac
  shift
done
if [[ ${2:-} == secret-tool && ${3:-} =~ ^(lookup|store|clear)$ ]]; then
  [[ $1 =~ ^[0-9]+$ ]] && (( $1 >= 120 )) || {
    printf '%s\n' "$3 has only $1 seconds for the keyring prompt" >>"$VM_TEST_WORK/short-secret-timeout"
    exit 1
  }
fi
exec /usr/bin/timeout "${args[@]}"
FAKE
cat >"$work/bin/secret-tool" <<'FAKE'
#!/bin/bash
set -eu
[[ ! -v vm_password ]]
[[ ${previous_password:-} != 'fixture secret with spaces!' ]]
printf '%s\n' "$*" >>"$VM_TEST_WORK/argv"
if [[ ${VM_TEST_SECRET_HOLD:-} == "$1" ]]; then
  trap 'touch "$VM_TEST_WORK/secret-canceled"; exit 143' TERM
  printf '%s\n' "$BASHPID" >"$VM_TEST_WORK/secret-held"
  while [[ ! -e $VM_TEST_WORK/release-secret ]]; do sleep 0.02; done
fi
value=''
case $1 in
  lookup) [[ -f $VM_TEST_WORK/vault ]] && printf '%s\n' 'fixture secret with spaces!' ;;
  store)
    IFS= read -r value || [[ -n $value ]]
    [[ $value == 'fixture secret with spaces!' ]]
    [[ ${VM_TEST_STORE_FAIL:-0} == 0 ]]
    touch "$VM_TEST_WORK/vault"
    ;;
  clear) [[ ${VM_TEST_CLEAR_FAIL:-0} == 0 ]] && rm -f "$VM_TEST_WORK/vault" ;;
  *) exit 77 ;;
esac
FAKE
cat >"$work/bin/xfreerdp3" <<'FAKE'
#!/bin/bash
set -eu
[[ ${WLOG_APPENDER:-} == CONSOLE && ${WLOG_LEVEL:-} == OFF ]]
[[ ! -v WLOG_PREFIX ]]
[[ ! -v vm_password ]]
[[ $* == /args-from:stdin ]]
printf '%s\n' "$*" >>"$VM_TEST_WORK/argv"
mapfile -t arguments
[[ ${arguments[0]} == /u:Tester && ${arguments[1]} == '/p:fixture secret with spaces!' &&
   ${arguments[2]} == /v:127.0.0.1:3389 && ${arguments[3]} == /cert:tofu && ${arguments[4]} == /sec:nla ]]
for argument in "${arguments[@]}"; do [[ $argument != /log-filters:* ]]; done
touch "$VM_TEST_WORK/rdp"
if [[ ${WLOG_FILTER:-} == com.freerdp.core.rdp:DEBUG,com.freerdp.client.x11:TRACE && ${VM_TEST_RDP_ACTIVATE:-1} == 1 ]]; then
  printf '%s\n' '[12:34:56:789] [1:2] [DEBUG][com.freerdp.core.rdp] - [rdp_client_transition_to_state]: CONNECTION_STATE_FINALIZATION_CLIENT_FONT_MAP --> CONNECTION_STATE_ACTIVE'
fi
case ${VM_TEST_RDP_ACTION:-} in
  hold)
    touch "$VM_TEST_WORK/rdp-held"
    while [[ ! -e $VM_TEST_WORK/release-rdp ]]; do sleep 0.02; done ;;
  add-usb) bash "${VM_TEST_TOOL%/*}/compose-edit.sh" --usb-bus live ;;
  other-rdp) touch "$VM_TEST_WORK/other-rdp" ;;
  guest-shutdown)
    rm -f -- "$VM_TEST_WORK/qemu-run" "$VM_TEST_WORK/container" "$OMARCHY_TOOL_VM_NET/ot-windows/brif/veth0" ;;
  delayed-shutdown) touch "$VM_TEST_WORK/qemu-shutdown-pending" ;;
  replace-run) printf '23456\n' >"$VM_TEST_WORK/qemu-run" ;;
  drop-usb) bash "${VM_TEST_TOOL%/*}/compose-edit.sh" ;;
  reinstall)
    "$VM_TEST_TOOL" windows-vm remove --keep-data
    "$VM_TEST_TOOL" windows-vm install 4 2 64 ;;
esac
if [[ ${VM_TEST_RDP_CLOSE_WINDOW:-1} == 1 ]]; then
  printf '%s\n' '[12:34:56:789] [1:2] [TRACE][com.freerdp.client.x11] - [xf_event_ClientMessage]: Main window closed'
fi
if [[ -n ${VM_TEST_RDP_SIGNAL:-} ]]; then kill -s "$VM_TEST_RDP_SIGNAL" "$$"; fi
exit "${VM_TEST_RDP_RC:-0}"
FAKE
chmod 700 "$work/bin/"*
tool="$repo/bin/gfa-tool"
export OMARCHY_TOOL_PRIV=pkexec VM_TEST_TOOL="$tool"

"$tool" status | jq -e '.modules["windows-vm"] | .available and (.installed | not)' >/dev/null
for service in active activatable absent; do
  keyring=true
  if [[ $service == absent ]]; then keyring=false; fi
  VM_TEST_SECRET_SERVICE="$service" "$tool" status |
    jq -e --argjson expected "$keyring" '.modules["windows-vm"].keyring == $expected' >/dev/null
done
[[ ! -s $work/argv ]]
compose="$OMARCHY_TOOL_VM_DIR/docker-compose.yml"
storage="$OMARCHY_TOOL_VM_DIR/storage"
shared="$OMARCHY_TOOL_VM_DIR/users/$EUID/shared"
mkdir "$HOME/Windows"
touch "$HOME/Windows/keep"
certs="$XDG_CONFIG_HOME/freerdp/server"
vm_cert="$certs/127.0.0.1_3389.pem"
mkdir -p -- "$certs"
touch "$vm_cert" "$certs/127.0.0.1_3390.pem" "$certs/192.0.2.5_3389.pem"

touch "$OMARCHY_TOOL_COMPOSE"
if "$tool" windows-vm install 4 2 64; then exit 1; fi
[[ ! -e $compose && ! -e $work/packages ]]
rm "$OMARCHY_TOOL_COMPOSE"
printf 'foreign:other\n' >"$work/container"
if VM_TEST_PREINSTALLED=1 "$tool" windows-vm install 4 2 64; then exit 1; fi
[[ ! -e $compose && ! -e $work/packages ]]
rm "$work/container"

# Start with no protected helpers, even if the failed prepare installed them.
rm -rf -- "$OMARCHY_TOOL_SYSTEM_DIR"
env -u XDG_CONFIG_HOME WAYLAND_DISPLAY=wayland-test HYPRLAND_INSTANCE_SIGNATURE=hypr-test \
  VM_TEST_AUTH_RECOVERY=1 "$tool" windows-vm install 4 2 64
diff -u <(printf '%s\n' write-compose 'start agent' write-compose) "$work/auth"
desktop="$OMARCHY_TOOL_APPLICATIONS_DIR/omarchy-tool-windows.desktop"
icon="$XDG_DATA_HOME/icons/hicolor/scalable/apps/omarchy-tool-windows.svg"
grep -Fx 'Name=Windows' "$desktop"
grep -Fx 'Name[es]=Windows' "$desktop"
grep -Fx 'Icon=omarchy-tool-windows' "$desktop"
[[ -s $icon ]]
if command -v desktop-file-validate >/dev/null; then desktop-file-validate "$desktop"; fi
sed -i 's/^Name=Windows$/Name=Windows VM/' "$desktop"
rm -- "$icon"
"$tool" apply
grep -Fxq 'Name=Windows' "$desktop"
[[ -s $icon ]]
[[ -f $work/packages ]]
diff -u <(printf '%s\n' docker docker-compose freerdp nftables) "$OMARCHY_TOOL_VM_DIR/packages"

# Model the dedicated bridge and redirect only the RDP probe to an accepted
# loopback connection. Use pipes with identical stream behavior in sandboxes.
export OMARCHY_TOOL_VM_NET="$work/net"
bridge="$OMARCHY_TOOL_VM_NET/ot-windows/brif"
mkdir -p "$bridge" "$OMARCHY_TOOL_VM_NET/veth0/brport"
cat >"$work/bin/python3" <<'FAKE'
#!/bin/bash
if [[ ${1:-} == -I && ${2:-} == */bin/windows-vm-rdp-ready.py && -v VM_TEST_READY_AFTER ]]; then
  count=0
  if [[ -f $VM_TEST_WORK/probe ]]; then count=$(<"$VM_TEST_WORK/probe"); fi
  printf '%s\n' "$((++count))" >"$VM_TEST_WORK/probe"
  ((VM_TEST_READY_AFTER > 0 && count >= VM_TEST_READY_AFTER))
  exit
fi
if [[ ${1:-} != -I || ${2:-} != */bin/windows-vm-rdp-ready.py || ! -v VM_TEST_RDP_FD ]]; then
  exec /usr/bin/python3 "$@"
fi
exec /usr/bin/python3 -I - "$2" <<'PY'
import os
import runpy
import socket
import sys
from contextlib import contextmanager
from types import SimpleNamespace

@contextmanager
def connect(address):
    assert address == ("127.0.0.1", 3389), address
    incoming, outgoing = map(int, os.environ["VM_TEST_RDP_FD"].split())
    with open(outgoing, "wb", buffering=0) as writer:
        yield SimpleNamespace(sendall=writer.write, makefile=lambda mode: open(incoming, mode))

socket.create_connection = connect
runpy.run_path(sys.argv[1], run_name="__main__")
PY
FAKE
chmod 700 "$work/bin/python3"
cat >"$work/bin/sleep" <<'FAKE'
#!/bin/bash
if [[ $* == 1 && -v VM_TEST_READY_AFTER && $VM_TEST_READY_AFTER != 0 ]]; then exit 0; fi
exec /usr/bin/sleep "$@"
FAKE
chmod 700 "$work/bin/sleep"
/usr/bin/python3 -I - "$tool" "$bridge" <<'PY'
import json
import os
from pathlib import Path
import socket
import subprocess
import sys

tool, bridge = sys.argv[1:]
port = Path(bridge) / "veth0"
request = bytes.fromhex("03 00 00 13 0e e0 00 00 00 00 00 01 00 08 00 03 00 00 00")
confirm = bytes.fromhex("03 00 00 13 0e d0 00 00 12 34 00 02 00 08 00 02 00 00 00")

def stream_fds():
    try:
        with socket.create_server(("127.0.0.1", 0)) as listener:
            listener.settimeout(2)
            with socket.create_connection(listener.getsockname(), timeout=2) as client:
                peer, _ = listener.accept()
                with peer:
                    client.setblocking(True)
                    return tuple(os.dup(stream.fileno()) for stream in (client, peer, peer, client))
    except PermissionError:
        # Anonymous pipes keep partial responses and the silent peer test usable.
        pass
    incoming, reply = os.pipe()
    received, outgoing = os.pipe()
    return incoming, reply, received, outgoing

def check(label, running, ready, response=b""):
    incoming, reply, received, outgoing = stream_fds()
    with open(reply, "wb", buffering=0) as peer, open(received, "rb") as sent:
        with open(incoming, "rb"), open(outgoing, "wb"):
            peer.write(response)
            modules = json.loads(subprocess.check_output(
                [tool, "status"], pass_fds=(incoming, outgoing), timeout=10,
                env=dict(os.environ, LANG="es", LC_ALL="", LC_MESSAGES="", VM_TEST_RDP_FD=f"{incoming} {outgoing}"),
            ))["modules"]
        status = modules["windows-vm"]
        assert modules["usb-windows"]["vmRunning"] is False, label
        summary = "En marcha" if running else "Instalada"
        assert status["installed"] and status["rdpClient"]
        assert (status["running"], status["rdpReady"], status["summary"]) == (
            running, ready, summary), (label, status)
        assert sent.read(len(request)) == (request if running else b""), label

check("stopped with an unrelated listener on the RDP port", False, False)
port.symlink_to("../../veth0/brport")
check("downloading before QEMU, with a silent proxy", True, False)
check("unrelated protocol", True, False, b"HTTP/1.1 200 OK\r\n\r\n")
check("truncated confirm", True, False, confirm[:-1])
check("RDP negotiation failure", True, False, confirm[:11] + bytes.fromhex("03 00 08 00 05 00 00 00"))
check("valid RDP confirm", True, True, confirm)
port.unlink()
check("stopped after removing the endpoint", False, False)
PY
# During the download there is a bridge endpoint and no QEMU PID. Run the
# command also used by the desktop entry and require it to open the console.
ln -s -- ../../veth0/brport "$bridge/veth0"
before=$(wc -l <"$work/argv")
failed=0
if VM_TEST_BROWSER_RC=3 "$tool" windows-vm console 2>"$work/error" ||
   ! grep -Fq 'http://127.0.0.1:8006/' "$work/error" ||
   ! grep -Fq 'Install Chromium' "$work/error"; then
  printf 'Console launch did not explain the missing browser\n' >&2
  failed=1
fi
: >"$work/browser"
VM_TEST_READY_AFTER=1 "$tool" windows-vm launch
grep -Fq 'Connect via RDP in GFA Tool once' "$work/notices"
if ! grep -Fxq 'http://127.0.0.1:8006/?resize=scale' "$work/browser" ||
   [[ -e $work/probe || -e $work/rdp || -e $work/stopped ]] ||
   tail -n "+$((before + 1))" "$work/argv" | grep -Fq -- '--env-file /dev/null up'; then
  printf 'Launch during the download did not open the console without Compose up\n' >&2
  failed=1
fi
((failed == 0))
# A running container must also have its Compose mounts corrected if a disk disappears.
export OMARCHY_TOOL_SHARE_BASES="$work/mnt"
mkdir -- "$OMARCHY_TOOL_SHARE_BASES"
missing_disk="$OMARCHY_TOOL_SHARE_BASES/disconnected disk"
mkdir -m 700 -- "$missing_disk"
bash "$repo/bin/compose-edit.sh" --share "$missing_disk"
grep -Fq -- "$missing_disk" "$compose"
rmdir -- "$missing_disk"
before=$(wc -l <"$work/argv")
if ! "$tool" windows-vm launch --no-rdp ||
   grep -Fq -- "$missing_disk" "$compose" ||
   ! tail -n "+$((before + 1))" "$work/argv" | grep -Fq -- '--env-file /dev/null up -d'; then
  printf 'Launch did not remove the missing disk and restart the running container\n' >&2
  exit 1
fi
rm -- "$bridge/veth0"
unset OMARCHY_TOOL_VM_NET

[[ ! -e $vm_cert && -f $certs/127.0.0.1_3390.pem && -f $certs/192.0.2.5_3389.pem ]]
[[ $(stat -c %a "$compose") == 600 && $(stat -c %a "$storage") == 700 &&
   $(stat -c %a "$shared") == 700 && -f $HOME/Windows/keep && ! -L $HOME/Windows ]]
grep -q 'dockurr/windows:6.06@sha256:' "$compose"
grep -q 'MANUAL: "Y"' "$compose"
if grep -q 'PASSWORD' "$compose"; then exit 1; fi
[[ -f $work/firewall-table && -f $work/firewall-enabled && -f $OMARCHY_TOOL_VM_RUN/ready ]]
gate=$(sed -n 's/^    entrypoint: \["\/bin\/bash", "-ec", "\(.*\)"\]$/\1/p' "$compose")
[[ -n $gate ]]
# Run the generated startup check and Samba patch with container paths
# substituted. The fixture models Dockur's empty-share permission branch.
cat >"$work/container-samba" <<'FAKE'
#!/bin/bash
set -eu
for dir in "$@"; do
  empty="N"
  if [ -z "$(ls -A "$dir")" ]; then
    empty="Y"
  fi
  if [[ $empty == "Y" ]]; then
    chmod 2777 -- "$dir"
  fi
done
FAKE
mkdir -m 700 -- "$work/container-shared" "$work/container-shared2"
sed -e "s|/run/samba.sh|$work/container-samba|" \
    -e 's|/usr/bin/tini -s /run/entry.sh|/bin/bash "$VM_TEST_WORK/container-samba" "$VM_TEST_WORK/container-shared" "${VM_TEST_EMPTY_ON_UP:-$VM_TEST_WORK/container-shared2}"|' \
    "$OMARCHY_TOOL_VM_RUN/start" >"$work/container-start"
gate=${gate//\/run\/omarchy-tool-firewall\/start/\"$work/container-start\"}
gate=${gate//\/run\/omarchy-tool-firewall\//"$OMARCHY_TOOL_VM_RUN/"}
printf '%s\n' "$gate" >"$work/console-gate"
bash -e "$work/console-gate"
[[ $(stat -c %a -- "$work/container-shared") == 700 && $(stat -c %a -- "$work/container-shared2") == 700 ]]
rm -- "$OMARCHY_TOOL_VM_RUN/ready" "$OMARCHY_TOOL_VM_RUN/start" "$work/firewall-table"
rmdir -- "$OMARCHY_TOOL_VM_RUN"
if bash -e "$work/console-gate" 2>"$work/error"; then exit 1; fi
grep -Fq 'Windows VM firewall is unavailable' "$work/error"
if VM_TEST_NFT_FAIL=apply "$work/bin/pkexec" /usr/bin/bash "$OMARCHY_TOOL_SYSTEM_DIR/root.sh" windows-vm firewall-boot; then exit 1; fi
[[ ! -e $OMARCHY_TOOL_VM_RUN/ready ]]
# A boot has no caller UID. Its rules must use the protected owner.
printf '%s\n' "$((EUID + 1))" >"$OMARCHY_TOOL_VM_DIR/owner"
VM_TEST_FIREWALL_UID=$((EUID + 1)) "$work/bin/pkexec" /usr/bin/bash "$OMARCHY_TOOL_SYSTEM_DIR/root.sh" windows-vm firewall-boot
printf '%s\n' "$EUID" >"$OMARCHY_TOOL_VM_DIR/owner"
[[ -f $OMARCHY_TOOL_VM_RUN/start ]]
bash -e "$work/console-gate"
[[ $(stat -c %a -- "$work/container-shared2") == 700 ]]
mv -- "$work/container-samba" "$work/patched-samba"
printf 'exit 0\n' >"$work/container-samba"
if bash -e "$work/console-gate" 2>"$work/error"; then exit 1; fi
grep -Fq 'Could not protect the Windows VM shared folder permissions.' "$work/error"
mv -fT -- "$work/patched-samba" "$work/container-samba"
if PKEXEC_UID=$EUID "$work/bin/pkexec" /usr/bin/bash "$OMARCHY_TOOL_SYSTEM_DIR/root.sh" windows-vm firewall-boot; then exit 1; fi
for nft_failure in apply verify; do
  before=$(wc -l <"$work/argv")
  if VM_TEST_NFT_FAIL="$nft_failure" "$tool" windows-vm launch --no-rdp 2>"$work/error"; then exit 1; fi
  grep -Fq 'Could not verify the Windows VM firewall.' "$work/error"
  [[ ! -e $OMARCHY_TOOL_VM_RUN/ready && ! -e $work/container ]]
  if tail -n "+$((before + 1))" "$work/argv" | grep -Fq -- '--env-file /dev/null up'; then exit 1; fi
done
chmod g+s -- "$shared"
[[ $(stat -c %a -- "$shared") == 2700 ]]
"$tool" windows-vm launch --no-rdp
[[ $(stat -c %a -- "$shared") == 700 ]]
# An existing VM needs a new container and bridge before its console is used.
sed -e '/^    entrypoint:/d' -e '/^      - type: bind$/,+5d' -e '/^networks:/,$d' "$compose" >"$work/legacy-compose"
cat "$work/legacy-compose" >"$compose"
touch "$storage/legacy-disk"
before=$(wc -l <"$work/argv")
OMARCHY_TOOL_VM_PID=23456 "$tool" windows-vm launch --no-rdp
[[ -f $storage/legacy-disk && -f $work/container ]]
rm -- "$storage/legacy-disk"
tail -n "+$((before + 1))" "$work/argv" | awk '
  /--env-file \/dev\/null down$/ { stopped = 1 }
  /--env-file \/dev\/null up -d$/ { started = stopped }
  END { exit !started }
'
# A mounted extra can be empty even when the path and mount are valid.
disk2="$work/mnt/second disk"
disk3="$work/mnt/third disk"
mkdir -m 700 -- "$disk2" "$disk3"
bash "$repo/bin/compose-edit.sh" --share "$disk2" --share "$disk3"
for disk in "$disk2" "$disk3"; do
  other=$disk3
  if [[ $disk == "$disk3" ]]; then other=$disk2; fi
  touch -- "$other/keep"
  before=$(wc -l <"$work/argv")
  if "$work/bin/pkexec" /usr/bin/bash "$OMARCHY_TOOL_SYSTEM_DIR/root.sh" windows-vm up 2>"$work/error"; then
    printf 'Started Windows with an empty extra share: %s\n' "$disk" >&2
    exit 1
  fi
  grep -Fq -- "The Windows VM share is empty: $disk. Add a file or unshare it." "$work/error"
  if tail -n "+$((before + 1))" "$work/argv" | grep -Fq -- '--env-file /dev/null up'; then exit 1; fi
  [[ $(stat -c %a -- "$disk") == 700 && -z $(ls -A -- "$disk") ]]
  unlink -- "$other/keep"
done
rm -f -- "$work/notices" "$work/browser"
if "$tool" windows-vm launch 2>"$work/error"; then exit 1; fi
grep -Fq -- "The Windows VM share is empty: $disk2. Add a file or unshare it." "$work/notices"
[[ ! -e $work/browser ]]
cp -- "$compose" "$work/current-compose"
sed 's|/bin/bash /run/omarchy-tool-firewall/start|/usr/bin/tini -s /run/entry.sh|' "$compose" >"$work/firewall-legacy-compose"
cat "$work/firewall-legacy-compose" >"$compose"
before=$(wc -l <"$work/argv")
if LC_ALL=es_ES.UTF-8 "$tool" windows-vm console 2>"$work/error"; then exit 1; fi
grep -Fq -- "La carpeta compartida de la VM de Windows está vacía: $disk2. Añade un archivo o deja de compartirla." "$work/error"
cmp -- "$compose" "$work/firewall-legacy-compose"
if tail -n "+$((before + 1))" "$work/argv" | grep -Fq -- '--env-file /dev/null up'; then exit 1; fi
touch -- "$disk2/keep" "$disk3/keep"
"$tool" windows-vm console
cmp -- "$compose" "$work/current-compose"

# On restart the disk becomes empty after root inspected it and before
# Samba starts. The generated container startup script still protects it.
"$tool" windows-vm stop
unlink -- "$work/stopped"
VM_TEST_EMPTY_ON_UP="$disk3" "$work/bin/pkexec" /usr/bin/bash "$OMARCHY_TOOL_SYSTEM_DIR/root.sh" windows-vm up
[[ $(stat -c %a -- "$disk3") == 700 && -z $(ls -A -- "$disk3") ]]
bash "$repo/bin/compose-edit.sh"
"$tool" status | jq -e '.modules | .["windows-vm"].installed and .["windows-disks"].available and .["usb-windows"].available' >/dev/null
# A same-version checkout must not publish changed helper bytes on stop.
mkdir -- "$work/checkout"
cp -a -- "$repo"/{bin,i18n,manifest.json} "$work/checkout/"
printf '\n# Same-version edit\n' >>"$work/checkout/bin/windows-vm.sh"
before=$(wc -l <"$work/argv")
if "$work/checkout/bin/gfa-tool" windows-vm stop 2>"$work/error"; then
  printf 'Same-version helper edit was accepted on stop\n' >&2
  exit 1
fi
grep -qF 'system-helpers reinstall' "$work/error"
[[ $(wc -l <"$work/argv") == "$before" && ! -e $work/stopped ]]
cmp -- "$repo/bin/windows-vm.sh" "$OMARCHY_TOOL_SYSTEM_DIR/windows-vm.sh"

# The verified package can take over at the same version.
touch "$work/checkout/.packaged"
"$work/checkout/bin/gfa-tool" windows-vm stop
[[ -f $work/stopped ]]
cmp -- "$work/checkout/bin/windows-vm.sh" "$OMARCHY_TOOL_SYSTEM_DIR/windows-vm.sh"
rm -- "$work/stopped"

rm -rf -- "$OMARCHY_TOOL_SYSTEM_DIR"
"$tool" windows-vm stop
[[ -f $work/stopped && -f $OMARCHY_TOOL_SYSTEM_DIR/SOURCE ]]
rm -- "$work/stopped"
# A protected dispatcher from a previous version must be refreshed before a
# streaming action, even when the previous version already had a VM helper.
sed -i '1c 0.0.44' "$OMARCHY_TOOL_SYSTEM_DIR/SOURCE"
cat >"$OMARCHY_TOOL_SYSTEM_DIR/windows-vm.sh" <<'FAKE'
#!/bin/bash
touch -- "$VM_TEST_WORK/stale-helper"
exit 77
FAKE
"$tool" windows-vm stop
[[ -f $work/stopped && ! -e $work/stale-helper ]]
[[ $(head -n1 "$OMARCHY_TOOL_SYSTEM_DIR/SOURCE") == "$(jq -r .version "$repo/manifest.json")" ]]
rm -- "$work/stopped"
if VM_TEST_SWAP_SOURCE=1 "$tool" windows-vm stop; then exit 1; fi
[[ ! -e $work/stopped ]]
"$tool" windows-vm stop
[[ -f $work/stopped ]]
if "$tool" windows-vm rdp Tester </dev/null; then exit 1; fi
export OMARCHY_TOOL_VM_PID=23456
export OMARCHY_TOOL_VM_STARTED=1234567890
if printf '%s\n' 'fixture secret with spaces!' | VM_TEST_RDP_RC=132 "$tool" windows-vm rdp Tester --stdin; then exit 1; fi
[[ ! -e $work/vault && ! -e $OMARCHY_TOOL_STATE_DIR/windows-vm.secret-stored ]]
for rdp_failure in 1 146; do
  if printf '%s\n' 'fixture secret with spaces!' | VM_TEST_RDP_RC="$rdp_failure" "$tool" windows-vm rdp Tester --stdin 2>"$work/error"; then
    printf 'RDP exit %s was treated as success\n' "$rdp_failure" >&2
    exit 1
  fi
  grep -qF 'Could not connect via RDP.' "$work/error"
  [[ ! -e $work/vault && ! -e $OMARCHY_TOOL_STATE_DIR/windows-vm.secret-stored ]]
done
# Changing the Compose file during RDP must not invalidate this installation.
compose_inode=$(stat -c %i -- "$compose")
printf '%s\n' 'fixture secret with spaces!' | WLOG_FILTER='com.freerdp:DEBUG' WLOG_PREFIX='untrusted' \
  VM_TEST_RDP_ACTION=add-usb VM_TEST_RDP_RC=12 "$tool" windows-vm rdp Tester --stdin
[[ $(stat -c %i -- "$compose") != "$compose_inode" ]]
[[ -f $work/vault ]] || { printf 'Compose edit blocked storage in the keyring\n' >&2; exit 1; }
compose_inode=$(stat -c %i -- "$compose")
if previous_password=inherited VM_TEST_RDP_ACTION=drop-usb VM_TEST_RDP_RC=154 "$tool" windows-vm rdp Tester; then exit 1; fi
[[ $(stat -c %i -- "$compose") != "$compose_inode" ]]
[[ ! -e $work/vault ]] || { printf 'Compose edit blocked removal from the keyring\n' >&2; exit 1; }
touch "$storage/windows.img"
install_stamp="$OMARCHY_TOOL_VM_DIR/install-id"
previous_install=$(<"$install_stamp")
printf '%s\n' 'fixture secret with spaces!' | VM_TEST_RDP_ACTION=reinstall "$tool" windows-vm rdp Tester --stdin
[[ -f $compose && -f $storage/windows.img && ! -e $work/vault && ! -e $OMARCHY_TOOL_STATE_DIR/windows-vm.secret-stored ]]
[[ -n $previous_install && $(<"$install_stamp") != "$previous_install" ]]
# An older installation with no ID file can still store its credentials.
rm -- "$install_stamp"
printf '%s\n' 'fixture secret with spaces!' | VM_TEST_RDP_ACTION=add-usb "$tool" windows-vm rdp Tester --stdin
WLOG_FILTER='' "$tool" windows-vm rdp Tester
[[ -f $work/rdp && -f $work/vault ]]

rm -f -- "$work/vault" "$OMARCHY_TOOL_STATE_DIR/windows-vm.secret-stored" "$work/notices"
printf '%s\n' 'fixture secret with spaces!' | VM_TEST_STORE_FAIL=1 "$tool" windows-vm rdp Tester --stdin 2>"$work/error"
grep -Fq 'Could not save the Remote Desktop password in the keyring.' "$work/error"
grep -Fq 'Could not save the Remote Desktop password in the keyring.' "$work/notices"
[[ ! -e $work/vault && ! -e $OMARCHY_TOOL_STATE_DIR/windows-vm.secret-stored ]]

wait_for_keyring_prompt() {
  local attempt
  for ((attempt=0; attempt<200; attempt++)); do
    [[ -s $work/secret-held ]] && return 0
    sleep 0.02
  done
  printf 'The keyring prompt did not start\n' >&2
  return 1
}

# A first-time store can wait for a keyring without blocking other mutations.
# Removal must leave the installation alone until the store has finished.
VM_TEST_SECRET_HOLD=store "$tool" windows-vm rdp Tester --stdin \
  <<< 'fixture secret with spaces!' &
session=$!
wait_for_keyring_prompt
flock -n "$XDG_RUNTIME_DIR/omarchy-tool.lock" true
if /usr/bin/timeout 5 "$tool" windows-vm remove --keep-data 2>"$work/error"; then exit 1; fi
grep -Fq 'Wait for the Windows keyring operation to finish.' "$work/error"
[[ -f $compose && ! -e $work/vault ]]
touch "$work/release-secret"
wait "$session"
[[ -f $work/vault && -f $OMARCHY_TOOL_STATE_DIR/windows-vm.secret-stored ]]

# Canceling after RDP closes must also terminate a pending store.
rm -f -- "$work/secret-held" "$work/release-secret" "$work/secret-canceled"
VM_TEST_SECRET_HOLD=store "$tool" windows-vm rdp Tester --stdin \
  <<< 'fixture secret with spaces!' >"$work/rdp-out" 2>"$work/error" &
session=$!
wait_for_keyring_prompt
kill -TERM "$session"
result=0
wait "$session" || result=$?
[[ $result == 143 && -e $work/secret-canceled && ! -s $work/rdp-out ]]
grep -Fq 'Remote Desktop was canceled.' "$work/error"

# The interactive credential wait is interruptible without starting FreeRDP.
for signal in HUP INT TERM; do
  rm -f -- "$work/secret-held" "$work/release-secret" "$work/secret-canceled" "$work/rdp"
  env --default-signal=INT VM_TEST_SECRET_HOLD=lookup "$tool" windows-vm rdp Tester 2>"$work/error" &
  session=$!
  wait_for_keyring_prompt
  flock -n "$XDG_RUNTIME_DIR/omarchy-tool.lock" true
  kill -s "$signal" "$session"
  case $signal in HUP) expected=129 ;; INT) expected=130 ;; TERM) expected=143 ;; esac
  result=0
  wait "$session" || result=$?
  [[ $result == "$expected" && -e $work/secret-canceled && ! -e $work/rdp ]]
  grep -Fq 'Remote Desktop was canceled.' "$work/error"
done

# A credential read against an old installation cannot start a new session.
rm -f -- "$work/secret-held" "$work/secret-canceled"
VM_TEST_SECRET_HOLD=lookup "$tool" windows-vm rdp Tester 2>"$work/error" &
session=$!
wait_for_keyring_prompt
printf '%s\n' 'a new installation' >"$install_stamp"
touch "$work/release-secret"
if wait "$session"; then exit 1; fi
grep -Fq 'The Windows VM changed during launch.' "$work/error"
[[ ! -e $work/rdp ]]
rm -f -- "$install_stamp" "$work/secret-held" "$work/release-secret"

# The panel can save credentials after an activated session exits cleanly
# without an X11 window-close event.
marker="$OMARCHY_TOOL_STATE_DIR/windows-vm.secret-stored"
rm -f -- "$work/vault" "$marker"
printf '%s\n' 'fixture secret with spaces!' | VM_TEST_RDP_CLOSE_WINDOW=0 "$tool" windows-vm rdp Tester --stdin
[[ -f $work/vault && -f $marker ]]

# Activated sessions save credentials even when the client times out or is
# displaced. Before activation those same codes cannot vouch for a password.
for ending in 3 5; do
  rm -f -- "$work/vault" "$marker"
  if printf '%s\n' 'fixture secret with spaces!' | VM_TEST_RDP_RC="$ending" VM_TEST_RDP_ACTIVATE=0 \
     "$tool" windows-vm rdp Tester --stdin 2>"$work/error"; then exit 1; fi
  [[ ! -e $work/vault && ! -e $marker ]]
  if printf '%s\n' 'fixture secret with spaces!' | VM_TEST_RDP_RC="$ending" \
     "$tool" windows-vm rdp Tester --stdin 2>"$work/error"; then exit 1; fi
  [[ -f $work/vault && -f $marker ]]
done

# Dockur hasn't written windows.boot yet. Only a negotiated response and a
# usable keyring entry for this installation allow RDP.
for fallback in stale legacy missing-password not-ready; do
  cp -- "$marker" "$work/account"
  case $fallback in
    stale) printf '%s\n' Tester "$previous_install" >"$marker" ;;
    legacy) printf '%s\n' Tester >"$marker" ;;
    missing-password) mv -- "$work/vault" "$work/saved-vault" ;;
  esac
  rm -f -- "$work/probe" "$work/stopped" "$work/browser" "$work/notices" "$work/rdp"
  readiness=1
  if [[ $fallback == not-ready ]]; then readiness=2; fi
  env -u LC_ALL LC_MESSAGES=es VM_TEST_READY_AFTER="$readiness" "$tool" windows-vm launch
  [[ -s $work/browser && ! -e $work/rdp && ! -e $work/stopped ]]
  grep -Fq 'Conectar por RDP de GFA Tool' "$work/notices"
  case $fallback in
    stale|legacy) [[ ! -e $work/probe ]] ;;
    not-ready) [[ $(<"$work/probe") == 1 ]] ;;
  esac
  mv -- "$work/account" "$marker"
  if [[ $fallback == missing-password ]]; then mv -- "$work/saved-vault" "$work/vault"; fi
done
rm -f -- "$work/probe" "$work/browser" "$work/rdp"
before=$(wc -l <"$work/argv")
VM_TEST_READY_AFTER=1 "$tool" windows-vm launch --keep-alive
[[ -f $work/rdp && ! -e $work/browser && ! -e $work/stopped && $(<"$work/probe") == 1 ]]
[[ $(tail -n "+$((before + 1))" "$work/argv" | grep -c '^lookup ') == 1 ]]
[[ ! -e $work/short-secret-timeout ]]

# The desktop launch path waits for the guest once Dockur reports disk boot.
# Both FreeRDP's activation and an ordinary session ending are required to stop.
touch "$storage/windows.boot"
: >"$OMARCHY_TOOL_STATE_DIR/windows-vm.secret-stored"
export VM_TEST_READY_AFTER=3
rm -f -- "$work/probe" "$work/stopped" "$work/browser" "$work/rdp"
rm -f -- "$bridge/veth0"
before=$(wc -l <"$work/argv")
sed -i '1c 0.0.44' "$OMARCHY_TOOL_SYSTEM_DIR/SOURCE"
VM_TEST_NOISY_START=1 "$tool" windows-vm launch >"$work/launch-out"
[[ ! -s $work/launch-out ]]
[[ -f $work/rdp && -f $work/stopped && ! -e $work/browser && $(<"$work/probe") == 3 ]]
tail -n "+$((before + 1))" "$work/argv" | grep -F -- '--env-file /dev/null up -d' >/dev/null
ln -s -- ../../veth0/brport "$bridge/veth0"
export OMARCHY_TOOL_VM_NET="$work/net"
diff -u <(printf '%s\n' Tester "legacy:$(stat -c '%d:%i' -- "$OMARCHY_TOOL_VM_DIR/owner")") "$marker"
rm -- "$work/probe" "$work/stopped" "$work/rdp"
: >"$marker"
VM_TEST_RDP_CLOSE_WINDOW=0 "$tool" windows-vm launch --keep-alive
[[ -f $work/rdp && ! -e $work/stopped && ! -e $work/browser ]]
diff -u <(printf '%s\n' Tester "legacy:$(stat -c '%d:%i' -- "$OMARCHY_TOOL_VM_DIR/owner")") "$marker"
rm -- "$work/probe" "$work/rdp"
"$tool" windows-vm launch --no-rdp
[[ ! -e $work/probe && ! -e $work/rdp && ! -e $work/browser && ! -e $work/stopped ]]

vm_launch_failure() {
  local notice=$1
  shift
  rm -f -- "$work/probe" "$work/stopped" "$work/browser" "$work/notices" "$work/rdp" "$work/other-rdp"
  if env "$@" "$tool" windows-vm launch 2>"$work/error"; then
    printf 'Windows launch unexpectedly succeeded\n' >&2
    return 1
  fi
  [[ ! -e $work/stopped && -s $work/browser ]]
  grep -Fq -- "$notice" "$work/notices"
}
vm_launch_failure 'Could not connect via RDP.' VM_TEST_RDP_ACTIVATE=0
vm_launch_failure 'Could not connect via RDP.' VM_TEST_RDP_ACTIVATE=0 VM_TEST_RDP_RC=146
vm_launch_failure 'Could not connect via RDP.' VM_TEST_RDP_RC=146
for signal in SEGV ABRT KILL; do
  vm_launch_failure 'Could not connect via RDP.' VM_TEST_RDP_SIGNAL="$signal" VM_TEST_RDP_CLOSE_WINDOW=0
done
vm_launch_failure 'Remote Desktop was canceled.' VM_TEST_RDP_SIGNAL=TERM VM_TEST_RDP_CLOSE_WINDOW=0
vm_launch_failure 'Remote Desktop was canceled.' VM_TEST_RDP_RC=145
vm_launch_failure 'Another Remote Desktop connection took over' VM_TEST_RDP_RC=5
vm_launch_failure 'Remote Desktop closed due to inactivity.' VM_TEST_RDP_RC=3
vm_launch_failure 'A Remote Desktop session is already open.' VM_TEST_OTHER_RDP=active
[[ ! -e $work/rdp ]]
vm_launch_failure 'A Remote Desktop session is already open.' VM_TEST_RDP_ACTION=other-rdp
[[ -e $work/rdp ]]
vm_launch_failure 'Could not check for other Remote Desktop connections.' VM_TEST_OTHER_RDP=error
vm_launch_failure 'Windows is still running.' VM_TEST_CANCEL_STOP=1
vm_launch_failure 'Could not shut down Windows.' VM_TEST_RDP_DURING_STOP=1
(
  # Advance the wait's clock through simulated fast and slow probes.
  # shellcheck source=bin/modules/windows-vm.sh
  source "$repo/bin/modules/windows-vm.sh"
  for latency in 0 1; do
    SECONDS=0
    windows_vm_rdp_ready() {
      SECONDS=$((SECONDS + latency))
      return 1
    }
    sleep() { SECONDS=$((SECONDS + $1)); }
    if windows_vm_wait_rdp || ((SECONDS < 150 || SECONDS > 153)); then
      printf 'RDP wait with latency %s lasted %s simulated seconds\n' "$latency" "$SECONDS" >&2
      exit 1
    fi
  done
)
vm_launch_failure 'Windows sigue encendido.' LC_ALL=es_ES.UTF-8 VM_TEST_RDP_RC=145
mkdir "$work/no-rdp-client"
find /usr/bin -maxdepth 1 -mindepth 1 ! -name xfreerdp3 -exec ln -s -t "$work/no-rdp-client" -- {} +
mv -- "$work/bin/xfreerdp3" "$work/rdp-client"
vm_launch_failure 'Install FreeRDP' PATH="$work/bin:$test_guard_dir:$work/no-rdp-client"
[[ ! -e $work/probe && ! -e $work/rdp ]]
mv -- "$work/rdp-client" "$work/bin/xfreerdp3"

cat >"$work/bin/pgrep" <<'FAKE'
#!/bin/bash
[[ -f $VM_TEST_WORK/qemu-run ]] || exit 1
cat -- "$VM_TEST_WORK/qemu-run"
# QEMU is still present on the first check after the client exits.
if [[ -e $VM_TEST_WORK/qemu-shutdown-pending ]]; then
  brif="$OMARCHY_TOOL_VM_NET/ot-windows/brif"
  rm -f -- "$VM_TEST_WORK"/{qemu-shutdown-pending,qemu-run,container} "$brif/veth0"
fi
FAKE
chmod 700 "$work/bin/pgrep"
for ending in 0 1 11 146; do
  rm -f -- "$work/probe" "$work/stopped" "$work/browser" "$work/notices"
  printf '12345\n' >"$work/qemu-run"
  touch "$work/container"
  action=delayed-shutdown
  close_window=0
  if [[ $ending == 11 ]]; then action=guest-shutdown; fi
  if [[ $ending == 146 ]]; then close_window=1; fi
  env -u OMARCHY_TOOL_VM_PID VM_TEST_RDP_ACTION="$action" VM_TEST_RDP_RC="$ending" \
    VM_TEST_RDP_CLOSE_WINDOW="$close_window" "$tool" windows-vm launch
  [[ ! -e $work/stopped && ! -e $work/browser && ! -e $work/notices && ! -e $work/container ]]
  ln -s -- ../../veth0/brport "$bridge/veth0"
done
printf '12345\n' >"$work/qemu-run"
touch "$work/container"
vm_launch_failure 'Could not connect via RDP.' -u OMARCHY_TOOL_VM_PID \
  VM_TEST_RDP_ACTION=guest-shutdown VM_TEST_RDP_ACTIVATE=0 VM_TEST_RDP_CLOSE_WINDOW=0
[[ -f $work/rdp && ! -e $work/qemu-run && ! -e $work/container ]]
ln -s -- ../../veth0/brport "$bridge/veth0"
touch "$work/container"
# A session that activated can end from inside Windows while QEMU stays up.
for ending in 0 1 2 11 12 146; do
  rm -f -- "$work/probe" "$work/stopped" "$work/browser" "$work/notices"
  printf '12345\n' >"$work/qemu-run"
  if ! env -u OMARCHY_TOOL_VM_PID VM_TEST_RDP_RC="$ending" VM_TEST_RDP_CLOSE_WINDOW=0 \
    "$tool" windows-vm launch >"$work/launch-out" 2>"$work/error"; then
    printf 'Windows launch failed after an active session ended with FreeRDP exit %s\n' "$ending" >&2
    cat -- "$work/error" >&2
    exit 1
  fi
  [[ $(<"$work/qemu-run") == 12345 && -e $work/container ]]
  [[ ! -e $work/stopped && ! -e $work/browser && ! -e $work/notices ]]
  [[ ! -s $work/launch-out && ! -s $work/error ]]
done
printf '12345\n' >"$work/qemu-run"
vm_launch_failure 'The Windows VM changed during launch.' -u OMARCHY_TOOL_VM_PID \
  VM_TEST_RDP_ACTION=replace-run VM_TEST_RDP_RC=146 VM_TEST_RDP_CLOSE_WINDOW=0
[[ $(<"$work/qemu-run") == 23456 && ! -e $work/stopped ]]
for ending in 0 146; do
  printf '12345\n' >"$work/qemu-run"
  vm_launch_failure 'The Windows VM changed during launch.' -u OMARCHY_TOOL_VM_PID \
    VM_TEST_RDP_ACTION=replace-run VM_TEST_RDP_RC="$ending"
  [[ $(<"$work/qemu-run") == 23456 && ! -e $work/stopped ]]
done
printf '12345\n' >"$work/qemu-run"
vm_launch_failure 'The Windows VM changed during launch.' -u OMARCHY_TOOL_VM_PID VM_TEST_RUN_DURING_STOP=replaced
[[ $(<"$work/qemu-run") == 23456 && ! -e $work/stopped ]]
rm -f -- "$work/probe" "$work/browser" "$work/notices"
printf '12345\n' >"$work/qemu-run"
env -u OMARCHY_TOOL_VM_PID VM_TEST_RUN_DURING_STOP=gone "$tool" windows-vm launch
[[ ! -e $work/stopped && ! -e $work/browser && ! -e $work/notices ]]
rm -- "$work/bin/pgrep"

rm -f -- "$work/probe" "$work/browser" "$work/notices" "$work/rdp"
VM_TEST_READY_AFTER=0 "$tool" windows-vm launch &
session=$!
for ((attempt=0; attempt<200; attempt++)); do
  [[ -f $work/probe ]] && break
  sleep 0.02
done
[[ -f $work/probe ]]
kill -TERM "$session"
wait "$session" && exit 1
[[ ! -e $work/rdp && ! -e $work/stopped && -s $work/browser ]]
grep -Fq 'Remote Desktop was canceled.' "$work/notices"

rm -f -- "$work/probe" "$work/rdp-held" "$work/stopped"
VM_TEST_RDP_ACTION=hold "$tool" windows-vm launch &
session=$!
for ((attempt=0; attempt<200; attempt++)); do
  [[ -f $work/rdp-held ]] && break
  sleep 0.02
done
[[ -f $work/rdp-held ]]
if "$tool" windows-vm launch || "$tool" windows-vm rdp Tester; then
  touch "$work/release-rdp"
  wait "$session"
  printf 'A duplicate RDP session was allowed\n' >&2
  exit 1
fi
[[ ! -e $work/stopped ]]
touch "$work/release-rdp"
wait "$session"
[[ -f $work/stopped ]]
rm -f -- "$work/probe" "$work/rdp-held" "$work/release-rdp" "$work/stopped" "$work/browser" "$work/notices"
VM_TEST_RDP_ACTION=hold "$tool" windows-vm launch &
session=$!
for ((attempt=0; attempt<200; attempt++)); do
  [[ -f $work/rdp-held ]] && break
  sleep 0.02
done
[[ -f $work/rdp-held ]]
kill -TERM "$session"
if wait "$session"; then exit 1; fi
[[ ! -e $work/stopped && -s $work/browser ]]
grep -Fq 'Remote Desktop was canceled.' "$work/notices"
vm_launch_failure 'Windows rejected the RDP credentials.' VM_TEST_RDP_RC=132 VM_TEST_RDP_ACTIVATE=0
[[ ! -e $work/vault ]]
vm_launch_failure 'Save your Windows credentials'
unset VM_TEST_READY_AFTER
printf '%s\n' 'fixture secret with spaces!' | "$tool" windows-vm rdp Tester --stdin
export OMARCHY_TOOL_VM_PID=""
if grep -rqF 'fixture secret with spaces!' "$work/argv" "$work/priv" "$OMARCHY_TOOL_VM_DIR" "$HOME" "$OMARCHY_TOOL_STATE_DIR"; then
  printf 'Windows credentials escaped the private channels\n' >&2
  exit 1
fi

touch "$storage/windows.img" "$shared/file-from-windows"
if "$tool" windows-vm remove </dev/null; then exit 1; fi
[[ -f $storage/windows.img && -f $compose ]]
touch "$vm_cert"
"$tool" windows-vm remove --keep-data
[[ ! -e $desktop && ! -e $icon ]]
[[ -f $storage/windows.img && -f $shared/file-from-windows && ! -e $compose && ! -e $work/vault &&
   -f $work/packages && -f $certs/127.0.0.1_3390.pem ]]
[[ -f $vm_cert ]] || { printf 'Keeping the VM disk removed its RDP certificate\n' >&2; exit 1; }
[[ ! -e $work/firewall-table && ! -e $work/firewall-enabled && ! -e $OMARCHY_TOOL_VM_RUN/ready ]]
"$tool" status | jq -e '.modules["windows-vm"].retained' >/dev/null
rmdir "$HOME/Windows" 2>/dev/null || rm -r "$HOME/Windows"
mkdir -p -- "$work/outside" "$work/linked-xdg/freerdp"
touch "$work/outside/127.0.0.1_3389.pem"
ln -s -- "$work/outside" "$work/linked-xdg/freerdp/server"
if VM_TEST_FREE_GIB=10 XDG_CONFIG_HOME="$work/linked-xdg" "$tool" windows-vm install 4 2 64 2>"$work/error"; then
  printf 'Unsafe certificate directory was accepted\n' >&2
  exit 1
fi
grep -qF "Could not clear the VM's local RDP certificate." "$work/error"
[[ -f $work/outside/127.0.0.1_3389.pem && ! -e $compose ]]
outside_config="$work/outside-config"
mkdir -p -- "$outside_config/freerdp/server"
outside_pin="$outside_config/freerdp/server/127.0.0.1_3389.pem"
touch "$outside_pin"
ln -s -- "$outside_config" "$HOME/unsafe-config"
if XDG_CONFIG_HOME="$HOME/unsafe-config" "$tool" windows-vm install 4 2 64 2>"$work/error"; then exit 1; fi
grep -qF "Could not clear the VM's local RDP certificate." "$work/error"
[[ -f $outside_pin && ! -e $compose ]]
touch "$work/not-a-config-directory"
if env -u LC_ALL LC_MESSAGES=es XDG_CONFIG_HOME="$work/not-a-config-directory" \
  "$tool" windows-vm install 4 2 64 2>"$work/error"; then
  exit 1
fi
grep -qF 'No se pudo borrar el certificado RDP local de la VM.' "$work/error"
mv -- "$XDG_CONFIG_HOME" "$HOME/dotfiles"
ln -s -- dotfiles "$XDG_CONFIG_HOME"
touch "$vm_cert"
ln -s -- "$HOME" "$work/linked-home"
HOME="$work/linked-home" XDG_CONFIG_HOME="$work/linked-home/.config" \
  VM_TEST_FREE_GIB=10 "$tool" windows-vm install 4 2 64
[[ ! -e $vm_cert && -f $certs/127.0.0.1_3390.pem && -f $certs/192.0.2.5_3389.pem ]]
[[ $(readlink "$HOME/Windows") == "$shared" ]]
# A terminal "N" must stop and remove the VM while retaining its disk.
# The PTY child expands the launcher path.
# shellcheck disable=SC2016
remove_from_terminal='exec "$VM_TEST_TOOL" windows-vm remove'
if printf 'cancel\n' | SHELL=/usr/bin/bash script -q -e -c "$remove_from_terminal" /dev/null; then exit 1; fi
[[ -f $storage/windows.img && -f $compose ]]
printf 'N\n' | SHELL=/usr/bin/bash script -q -e -c "$remove_from_terminal" /dev/null
[[ -f $storage/windows.img && ! -e $compose ]]
"$tool" windows-vm install 4 2 64
chmod 0666 "$compose"
if "$tool" windows-vm stop; then exit 1; fi
chmod 0600 "$compose"
touch "$OMARCHY_TOOL_COMPOSE"
if bash "$repo/bin/compose-edit.sh" --usb-bus live; then exit 1; fi
rm "$OMARCHY_TOOL_COMPOSE"
bash "$repo/bin/compose-edit.sh" --usb-bus live
grep -q '/dev/bus/usb:/dev/bus/usb' "$compose"
[[ $(stat -c %a "$compose") == 600 ]]

# The fixture represents another desktop account by changing the UID in the
# protected owner file and giving the caller its own home and tool state.
owner="$OMARCHY_TOOL_VM_DIR/owner"
printf '%s\n' "$((EUID + 1))" >"$owner"
if "$work/bin/pkexec" /usr/bin/bash "$OMARCHY_TOOL_SYSTEM_DIR/root.sh" windows-vm remove --delete-data; then exit 1; fi
cp -- "$compose" "$work/foreign-compose"
bash "$repo/bin/compose-edit.sh"
if bash "$repo/bin/compose-edit.sh" --usb-bus live; then exit 1; fi
mkdir "$work/other-home"
HOME="$work/other-home" XDG_CONFIG_HOME="$work/other-home/.config" \
  XDG_DATA_HOME="$work/other-home/.local/share" OMARCHY_TOOL_CONFIG_DIR="$work/other-config" \
  OMARCHY_TOOL_STATE_DIR="$work/other-state" OMARCHY_TOOL_APPLICATIONS_DIR="$work/other-apps" \
  "$tool" uninstall --delete-vm-data
cmp -- "$compose" "$work/foreign-compose"
[[ -f $storage/windows.img && -f $OMARCHY_TOOL_SYSTEM_DIR/windows-vm.sh ]]
[[ -f $work/firewall-table && -f $work/firewall-enabled && -f $OMARCHY_TOOL_VM_RUN/ready ]]
printf '%s\n' "$EUID" >"$owner"

if "$work/bin/pkexec" /usr/bin/bash "$OMARCHY_TOOL_SYSTEM_DIR/root.sh" windows-vm usb attach 1234:abcd; then exit 1; fi
[[ -f $work/usb-inspected ]]
ln -s -- "$work/outside/127.0.0.1_3389.pem" "$vm_cert"
printf '%s\n' 'fixture secret with spaces!' | OMARCHY_TOOL_VM_PID=23456 "$tool" windows-vm rdp Tester --stdin
if VM_TEST_CLEAR_FAIL=1 "$tool" windows-vm remove --delete-data; then exit 1; fi
[[ -f $work/vault && ! -e $owner && ! -e $storage ]]
rm -f -- "$work/secret-held" "$work/release-secret" "$work/secret-canceled"
VM_TEST_SECRET_HOLD=clear "$tool" windows-vm remove --delete-data &
session=$!
wait_for_keyring_prompt
flock -n "$XDG_RUNTIME_DIR/omarchy-tool.lock" true
kill -TERM "$session"
result=0
wait "$session" || result=$?
[[ $result == 143 && -e $work/secret-canceled && -f $work/vault && -f $marker ]]
"$tool" windows-vm remove --delete-data
[[ ! -e $storage && ! -e $owner && -f $HOME/Windows/file-from-windows && ! -e $compose && -f $work/packages ]]
[[ -L $vm_cert && -f $work/outside/127.0.0.1_3389.pem && ! -e $work/vault ]]
rm -- "$vm_cert"
"$tool" windows-vm packages-remove --owned
[[ ! -e $work/packages ]]

# Uninstall after removal still preserves the complete shared folder.
shared_tools="$shared/Omarchy Tool"
return_usb="$shared_tools/Devolver periféricos a Linux.cmd"
mkdir -p -- "$shared_tools/Periféricos" "$shared_tools/Discos"
touch "$shared_tools/Periféricos/user-file" "$shared_tools/Discos/discos.txt" "$return_usb"
"$tool" uninstall
[[ -f $shared_tools/Periféricos/user-file && -f $shared_tools/Discos/discos.txt &&
   -f $return_usb && -f $shared/file-from-windows ]] ||
  { printf 'Uninstall removed files from the retained share\n' >&2; exit 1; }

"$tool" windows-vm install 4 2 64
touch "$storage/windows.img"
touch "$vm_cert"
printf '%s\n' 'fixture secret with spaces!' | OMARCHY_TOOL_VM_PID=23456 "$tool" windows-vm rdp Tester --stdin
"$tool" uninstall --keep-vm-data
[[ -f $storage/windows.img && -f $shared/file-from-windows && ! -e $compose && ! -e $work/vault &&
   ! -e $desktop && ! -e $icon && ! -e $OMARCHY_TOOL_SYSTEM_DIR &&
   ! -e $vm_cert ]]
[[ ! -e $work/firewall-table && ! -e $work/firewall-enabled && ! -e $OMARCHY_TOOL_VM_RUN/ready ]]
# v0.0.44 had a dispatcher but no Windows VM helper.
mkdir -- "$OMARCHY_TOOL_SYSTEM_DIR"
printf '0.0.44\n' >"$OMARCHY_TOOL_SYSTEM_DIR/SOURCE"
cat >"$OMARCHY_TOOL_SYSTEM_DIR/root.sh" <<'FAKE'
#!/bin/bash
touch -- "$VM_TEST_WORK/stale-dispatcher"
exit 77
FAKE
# A disk retained before storage metadata existed can still be reused.
rm -- "$OMARCHY_TOOL_VM_DIR/retained-disk"
VM_TEST_FREE_GIB=10 "$tool" windows-vm install 4 2 64
[[ ! -e $work/stale-dispatcher && -f $OMARCHY_TOOL_SYSTEM_DIR/windows-vm.sh ]]
printf 'preserve the Omarchy compose\n' >"$OMARCHY_TOOL_COMPOSE"
"$tool" uninstall --delete-vm-data
grep -qxF 'preserve the Omarchy compose' "$OMARCHY_TOOL_COMPOSE"
[[ ! -e $storage && -f $shared/file-from-windows && ! -e $compose && -f $work/packages ]]

rm -- "$OMARCHY_TOOL_COMPOSE"
"$tool" windows-vm install 4 2 64
"$tool" windows-vm remove --keep-data
[[ ! -e $storage && ! -e $owner && ! -e $compose && -f $shared/file-from-windows ]] ||
  {
    printf 'Removal retained VM state or the shared file is inaccessible or missing\n' >&2
    stat -c '%F %n' -- "$shared/file-from-windows" >&2 || true
    namei -l -- "$shared/file-from-windows" >&2 || true
    exit 1
  }
VM_TEST_FREE_GIB=10 "$tool" status | jq -e '.modules["windows-vm"] | (.hasStorage == false) and (.retained == false) and .freeGiB == 10' >/dev/null
if VM_TEST_FREE_GIB=10 "$tool" windows-vm install 4 2 64; then exit 1; fi
VM_TEST_FREE_GIB=74 "$tool" windows-vm install 4 2 64
touch "$storage/windows.img" "$vm_cert"
if OMARCHY_TOOL_PRIV=false "$tool" windows-vm remove --delete-data; then exit 1; fi
[[ -f $storage/windows.img && -f $compose && -f $vm_cert ]]
XDG_CONFIG_HOME='' "$tool" windows-vm remove --delete-data
[[ ! -e $storage && ! -e $compose ]]
[[ ! -e $vm_cert ]] || { printf 'Deleting the VM disk kept its RDP certificate\n' >&2; exit 1; }
[[ -f $certs/127.0.0.1_3390.pem && -f $certs/192.0.2.5_3389.pem ]]
printf 'Windows VM fixtures passed\n'
