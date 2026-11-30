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
    [[ -f $VM_TEST_WORK/firewall-enabled && -f $VM_TEST_WORK/firewall-table && -f $OMARCHY_TOOL_VM_RUN/ready ]]
    grep -Fxq '    restart: "no"' "$6"
    grep -Fxq '      com.docker.network.bridge.name: ot-windows' "$6"
    grep -Fxq '          create_host_path: false' "$6"
    [[ $(sed -n '/^    ports:$/,/^    volumes:$/p' "$6" | sed '1d;$d') == \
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
cat >"$work/bin/secret-tool" <<'FAKE'
#!/bin/bash
set -eu
[[ ! -v vm_password ]]
printf '%s\n' "$*" >>"$VM_TEST_WORK/argv"
value=''
case $1 in
  lookup) [[ -f $VM_TEST_WORK/vault ]] && printf '%s\n' 'fixture secret with spaces!' ;;
  store)
    IFS= read -r value || [[ -n $value ]]
    [[ $value == 'fixture secret with spaces!' ]]
    touch "$VM_TEST_WORK/vault"
    ;;
  clear) [[ ${VM_TEST_CLEAR_FAIL:-0} == 0 ]] && rm -f "$VM_TEST_WORK/vault" ;;
  *) exit 77 ;;
esac
FAKE
cat >"$work/bin/xfreerdp3" <<'FAKE'
#!/bin/bash
set -eu
[[ ! -v WLOG_FILTER ]] || exit 1
[[ ${WLOG_APPENDER:-} == CONSOLE && ${WLOG_LEVEL:-} == OFF ]]
[[ ! -v vm_password ]]
[[ $* == /args-from:stdin ]]
printf '%s\n' "$*" >>"$VM_TEST_WORK/argv"
mapfile -t arguments
[[ ${arguments[0]} == /u:Tester && ${arguments[1]} == '/p:fixture secret with spaces!' &&
   ${arguments[2]} == /v:127.0.0.1:3389 && ${arguments[3]} == /cert:tofu && ${arguments[4]} == /sec:nla ]]
touch "$VM_TEST_WORK/rdp"
case ${VM_TEST_RDP_ACTION:-} in
  add-usb) bash "${VM_TEST_TOOL%/*}/compose-edit.sh" --usb-bus live ;;
  drop-usb) bash "${VM_TEST_TOOL%/*}/compose-edit.sh" ;;
  reinstall)
    "$VM_TEST_TOOL" windows-vm remove --keep-data
    "$VM_TEST_TOOL" windows-vm install 4 2 64 ;;
esac
exit "${VM_TEST_RDP_RC:-0}"
FAKE
chmod 700 "$work/bin/"*
tool="$repo/bin/omarchy-tool"
export OMARCHY_TOOL_PRIV=pkexec VM_TEST_TOOL="$tool"

"$tool" status | jq -e '.modules["windows-vm"] | .available and (.installed | not)' >/dev/null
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
env -u XDG_CONFIG_HOME WAYLAND_DISPLAY=wayland-test VM_TEST_AUTH_RECOVERY=1 "$tool" windows-vm install 4 2 64
diff -u <(printf '%s\n' write-compose 'start agent' write-compose) "$work/auth"
[[ -f $work/packages ]]
diff -u <(printf '%s\n' docker docker-compose freerdp nftables) "$OMARCHY_TOOL_VM_DIR/packages"

# Model the dedicated bridge and redirect only the RDP probe to an accepted
# loopback connection. Use pipes with identical stream behavior in sandboxes.
export OMARCHY_TOOL_VM_NET="$work/net"
bridge="$OMARCHY_TOOL_VM_NET/ot-windows/brif"
mkdir -p "$bridge" "$OMARCHY_TOOL_VM_NET/veth0/brport"
cat >"$work/bin/python3" <<'FAKE'
#!/bin/bash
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
"$tool" windows-vm launch
if ! grep -Fxq 'http://127.0.0.1:8006/?resize=scale' "$work/browser" ||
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
if "$work/checkout/bin/omarchy-tool" windows-vm stop 2>"$work/error"; then
  printf 'Same-version helper edit was accepted on stop\n' >&2
  exit 1
fi
grep -qF 'system-helpers reinstall' "$work/error"
[[ $(wc -l <"$work/argv") == "$before" && ! -e $work/stopped ]]
cmp -- "$repo/bin/windows-vm.sh" "$OMARCHY_TOOL_SYSTEM_DIR/windows-vm.sh"

# The verified package can take over at the same version.
touch "$work/checkout/.packaged"
"$work/checkout/bin/omarchy-tool" windows-vm stop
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
if printf '%s\n' 'fixture secret with spaces!' | VM_TEST_RDP_RC=132 "$tool" windows-vm rdp Tester --stdin; then exit 1; fi
[[ ! -e $work/vault && ! -e $OMARCHY_TOOL_STATE_DIR/windows-vm.secret-stored ]]
for rdp_failure in 1 145; do
  if printf '%s\n' 'fixture secret with spaces!' | VM_TEST_RDP_RC="$rdp_failure" "$tool" windows-vm rdp Tester --stdin 2>"$work/error"; then
    printf 'RDP exit %s was treated as success\n' "$rdp_failure" >&2
    exit 1
  fi
  grep -qF 'Could not connect via RDP.' "$work/error"
  [[ ! -e $work/vault && ! -e $OMARCHY_TOOL_STATE_DIR/windows-vm.secret-stored ]]
done
# Changing the Compose file during RDP must not invalidate this installation.
compose_inode=$(stat -c %i -- "$compose")
printf '%s\n' 'fixture secret with spaces!' | WLOG_FILTER='com.freerdp:DEBUG' \
  VM_TEST_RDP_ACTION=add-usb VM_TEST_RDP_RC=12 "$tool" windows-vm rdp Tester --stdin
[[ $(stat -c %i -- "$compose") != "$compose_inode" ]]
[[ -f $work/vault ]] || { printf 'Compose edit blocked storage in the keyring\n' >&2; exit 1; }
compose_inode=$(stat -c %i -- "$compose")
if VM_TEST_RDP_ACTION=drop-usb VM_TEST_RDP_RC=154 "$tool" windows-vm rdp Tester; then exit 1; fi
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
   ! -e $OMARCHY_TOOL_APPLICATIONS_DIR/omarchy-tool-windows.desktop && ! -e $OMARCHY_TOOL_SYSTEM_DIR &&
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
