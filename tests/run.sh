#!/bin/bash

# Backend tests for gfa-tool. Runs against a throwaway config, state,
# applications dir, menu and VM compose, so it never touches the real system.
# All privileged helpers run unprivileged against this scratch tree.
#
#   tests/run.sh

set -uo pipefail
unset LC_ALL LC_MESSAGES
export LANG=es

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tool="$repo/bin/gfa-tool"
work=$(mktemp -d "${OMARCHY_TOOL_TEST_PARENT:-/tmp}/omarchy-tool-test.XXXXXX") || exit 1
trap 'rm -rf -- "$work"' EXIT
# shellcheck source=tests/command-guards.sh
source "$repo/tests/command-guards.sh"
test_guard_init "$work" || exit 1
umask 022
disk_work="$work/mnt"
export OMARCHY_TOOL_SYSTEM_DIR="$work/system" OMARCHY_TOOL_SHARE_BASES="$disk_work"
export OMARCHY_TOOL_TRUSTED_UID="$EUID"
export XDG_RUNTIME_DIR="$work/runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$work/runtime/bus"
unset WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP
export HYPRLAND_INSTANCE_SIGNATURE=hypr-test
mkdir -m 700 "$XDG_RUNTIME_DIR"

export OMARCHY_TOOL_CONFIG_DIR="$work/config"
export OMARCHY_TOOL_STATE_DIR="$work/my state"
export OMARCHY_TOOL_APPLICATIONS_DIR="$work/applications"
app_entry="$OMARCHY_TOOL_APPLICATIONS_DIR/gfa-tool.desktop"
export OMARCHY_TOOL_MENU_FILE="$work/omarchy-menu.jsonc"
export OMARCHY_TOOL_COMPOSE="$work/docker-compose.yml"
fake_system_priv="$repo/tests/fixtures/fake-system-priv"
export OMARCHY_TOOL_PRIV="$fake_system_priv" OMARCHY_TOOL_TEST_PRIV_LOG="$work/default-priv.log"
# Every thumbnailer/package test stays inside this fake home and system bin.
export HOME="$work/home"
export XDG_DATA_HOME="$HOME/.local/share" XDG_CACHE_HOME="$HOME/.cache" XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state"
export OMARCHY_TOOL_EXE_BIN_DIR="$work/system-bin"
export OMARCHY_TOOL_THUMBNAILERS_DIR="$XDG_DATA_HOME/thumbnailers"
# An Arch os-release, whatever the host is; tests/distro.sh tries the others.
printf '%s\n' 'NAME="Arch Linux"' 'PRETTY_NAME="Arch Linux"' 'ID=arch' >"$work/os-release"
export OMARCHY_TOOL_OS_RELEASE="$work/os-release"
# Not image-based, whatever the host is; tests/distro.sh tries the marker.
export OMARCHY_TOOL_OSTREE_BOOTED="$work/no-ostree-booted"
# Lets bin/distro.sh honour both fakes even as root (see distro_detect).
export OMARCHY_TOOL_TEST=1
mkdir -p "$HOME" "$OMARCHY_TOOL_EXE_BIN_DIR"
# Never see the real Windows VM: "no VM" unless a test sets a fake pid.
export OMARCHY_TOOL_VM_PID=""
export OMARCHY_TOOL_HYPR_DIR="$work/hypr"
export OMARCHY_TOOL_PLUGINS_DIR="$work/plugins"
export OMARCHY_TOOL_PACKAGE_DIR="$work/no-package"
# Never reach the real desktop: any notification a test triggers is logged
# here instead of popping up.
mkdir -p "$work/quiet-bin"
ln -s -- "$test_guard_dir/reject" "$work/quiet-bin/nmcli" || exit 1
printf '#!/bin/bash\necho "$*" >>"%s/notify-all.log"\n' "$work" >"$work/quiet-bin/omarchy-notification-send"
chmod +x "$work/quiet-bin/omarchy-notification-send"
export PATH="$work/quiet-bin:$PATH"
cat >"$work/quiet-bin/findmnt" <<'FAKE'
#!/bin/bash
if [[ "$*" == '--noheadings --mountpoint '* && ${3%/*} == "$OMARCHY_TOOL_SHARE_BASES" ]]; then
  [[ -d $3 ]]
else
  exec /usr/bin/findmnt "$@"
fi
FAKE
printf '%s\n' '#!/bin/bash' 'exit 77' >"$work/quiet-bin/docker"
cp -- "$work/quiet-bin/docker" "$work/quiet-bin/docker-compose"
chmod +x -- "$work/quiet-bin/"{findmnt,docker,docker-compose}

export OMARCHY_TOOL_OMARCHY="$work/fake-omarchy"
export OMARCHY_TOOL_SHELL_JSON="$work/shell.json"
# Fake `omarchy plugin list|enable|disable`: the plugin list lives in a JSON
# file; enable/disable flip it and log their arguments.
printf '%s\n' '[{"id":"omarchy.clock","name":"Clock","kinds":["bar-widget"],"enabled":true,"firstParty":true},
{"id":"io.github.gsus67.omarchy-tool","name":"GFA Tool","kinds":["bar-widget"],"enabled":true,"firstParty":false},
{"id":"acme.weather","name":"Weather","kinds":["bar-widget"],"enabled":true,"firstParty":false},
{"id":"acme.dock","name":"Dock","kinds":["panel"],"enabled":false,"firstParty":false},
{"id":"acme.bar","name":"Acme Bar","kinds":["bar"],"enabled":false,"firstParty":false}]' >"$work/plugins.json"
printf '%s\n' '{"bar":{"layout":{"left":[{"id":"omarchy.menu"}],"right":[{"id":"omarchy.tray"},{"id":"acme.weather"},{"id":"omarchy.clock"}]}}}' >"$work/shell.json"
cat >"$OMARCHY_TOOL_OMARCHY" <<FAKE
#!/bin/bash
list="$work/plugins.json"
[[ \$1 == plugin ]] || exit 1
case \$2 in
  list) cat "\$list" ;;
  enable|disable)
    echo "\$2 \${*:3}" >>"$work/plugin-calls.log"
    value=\$([[ \$2 == enable ]] && echo true || echo false)
    jq --arg id "\$3" --argjson v "\$value" 'map(if .id == \$id then .enabled = \$v else . end)' "\$list" >"\$list.tmp" && mv "\$list.tmp" "\$list" ;;
  *) exit 1 ;;
esac
FAKE
chmod +x "$OMARCHY_TOOL_OMARCHY"
mkdir -p "$OMARCHY_TOOL_HYPR_DIR"
printf -- '-- user config\nrequire("hypr.bindings")\n' >"$OMARCHY_TOOL_HYPR_DIR/hyprland.lua"
cp "$OMARCHY_TOOL_HYPR_DIR/hyprland.lua" "$work/hyprland-original"
export OMARCHY_TOOL_WINDOWS_SHARED="$work/Windows"
export OMARCHY_TOOL_UDEV_RULES="$work/70-omarchy-tool-webhid.rules"
export OMARCHY_TOOL_HIDRAW_SYS="$work/sys"
export OMARCHY_TOOL_USB_SYS="$work/usb"
# No SSH server unless tests/ssh-port.sh fakes one: status never asks the real
# systemctl, ss or firewall.
export OMARCHY_TOOL_SSHD="$work/no-sshd" OMARCHY_TOOL_SSH_STATE="$work/ssh-port-state"
export OMARCHY_TOOL_UFW_CONF="$work/ufw.conf"
fake_usb() {
  mkdir -p "$OMARCHY_TOOL_USB_SYS/$1"
  printf '%s\n' "$2" >"$OMARCHY_TOOL_USB_SYS/$1/idVendor"
  printf '%s\n' "$3" >"$OMARCHY_TOOL_USB_SYS/$1/idProduct"
  printf '%s\n' "$4" >"$OMARCHY_TOOL_USB_SYS/$1/bDeviceClass"
  printf '%s\n' "$5" >"$OMARCHY_TOOL_USB_SYS/$1/manufacturer"
  printf '%s\n' "$6" >"$OMARCHY_TOOL_USB_SYS/$1/product"
}
fake_usb 1-3 093a 822a 00 GLORIOUS "Model O 2 Wireless"
fake_usb 1-4 1b1c 2b0d 00 Corsair "CORSAIR VANGUARD 96"
fake_usb usb1 1d6b 0002 09 Linux "xHCI Host Controller"
fake_usb 1-14 8087 0033 e0 "" ""
export OMARCHY_TOOL_USB_IDS="$work/usb.ids"
printf '8087  Intel Corp.\n\t0032  AX210 Bluetooth\n\t0033  AX211 Bluetooth\n8088  Other\n' >"$OMARCHY_TOOL_USB_IDS"
fake_hid() {
  mkdir -p "$OMARCHY_TOOL_HIDRAW_SYS/$1/device"
  printf 'HID_ID=%s\nHID_NAME=%s\n' "$2" "$3" >"$OMARCHY_TOOL_HIDRAW_SYS/$1/device/uevent"
}
fake_hid hidraw5 0003:00001B1C:00002B0D "Corsair CORSAIR VANGUARD 96 Keyboard"
fake_hid hidraw6 0003:00001B1C:00002B0D "Corsair CORSAIR VANGUARD 96 Keyboard"
fake_hid hidraw2 0003:0000093A:0000822A "GLORIOUS Model O 2 Wireless"
fake_hid hidraw9 0005:0000046D:0000B023 "Bluetooth thing"
winroot="$OMARCHY_TOOL_WINDOWS_SHARED/Omarchy Tool"
winfolder="$winroot/Discos"
usbfolder="$winroot/Periféricos"
mkdir -p "$OMARCHY_TOOL_WINDOWS_SHARED"
mkdir -p "$OMARCHY_TOOL_APPLICATIONS_DIR" "$disk_work/disk-a" "$disk_work/disk b" "$disk_work/disk-c"

desktop="$OMARCHY_TOOL_APPLICATIONS_DIR/windows-vm.desktop"
cat >"$desktop" <<'EOF'
[Desktop Entry]
Name=Windows
Exec=uwsm app -- omarchy-windows-vm launch
Icon=windows
Type=Application
EOF

compose="$OMARCHY_TOOL_COMPOSE"
cat >"$compose" <<'EOF'
services:
  windows:
    image: dockurr/windows
    environment:
      VERSION: "11"
      ARGUMENTS: "-rtc base=localtime,clock=host,driftfix=slew"
    devices:
      - /dev/kvm
      - /dev/net/tun
    volumes:
      - /var/lib/omarchy/windows/mounts/users/1000/storage:/storage
      - /var/lib/omarchy/windows/mounts/users/1000/shared:/shared
    restart: "no"
EOF
chmod 0640 "$compose"
cp "$compose" "$work/compose-original"

cat >"$OMARCHY_TOOL_MENU_FILE" <<'EOF'
{
  // user comment
  "personal": {"icon":"x","label":"Personal"},
}
EOF
cp "$OMARCHY_TOOL_MENU_FILE" "$work/menu-original"

failures=0
pass() { echo "ok   - $1"; }
bad() { echo "FAIL - $1"; failures=$((failures + 1)); }
check() { if eval "$2"; then pass "$1"; else bad "$1"; fi; }

# Exercise direct invocation in isolation, including the old run.sh redirects.
direct_tests="$work/direct-tests"
mkdir -p "$direct_tests/scripts" "$direct_tests/home" "$direct_tests/cwd"
printf '%s\n' ': > unexpected-suite-run' >"$direct_tests/scripts/run.sh"
mapfile -t sourced_tests < <(sed -n 's@^source "\$repo/tests/\([^\"]*\.sh\)"$@\1@p' "$repo/tests/run.sh")
for sourced_test in "${sourced_tests[@]}"; do
  cp -- "$repo/tests/$sourced_test" "$direct_tests/scripts/"
  check "$sourced_test rejects direct invocation without writing" \
    '! (cd "$direct_tests/cwd" && env -i PATH="$PATH" HOME="$direct_tests/home" TMPDIR="$direct_tests/cwd" bash -eu -- "$direct_tests/scripts/$sourced_test") 2>"$direct_tests/error" && grep -Fxq "Run this test with bash tests/run.sh." "$direct_tests/error" && [[ -z $(find "$direct_tests/home" "$direct_tests/cwd" -mindepth 1 -print -quit) ]]'
done

# Wait up to 5 s for a background command to log a line matching $2 in $1.
wait_for() {
  local _
  for _ in {1..50}; do
    grep -q -- "$2" "$1" 2>/dev/null && return 0
    sleep 0.1
  done
  return 1
}
wd() { "$tool" status | jq -r ".modules[\"windows-disks\"]$1"; }

# The standalone app uses this same isolated home and shell configuration.
# shellcheck source=tests/app.sh
source "$repo/tests/app.sh"

check "status is valid JSON" '[[ $(wd .enabled) == false ]]'
check "summary says disabled" '[[ $(wd .summary) == Desactivado ]]'
check "starts with no disks" '[[ $(wd ".disks | length") == 0 ]]'

# Choosing disks while off only saves the choice.
"$tool" windows-disks add "$disk_work/disk-a" DiskA
"$tool" windows-disks add "$disk_work/disk b/" "Disk B"
check "adds two disks" '[[ $(wd ".disks | length") == 2 ]]'
check "trailing slash is stripped" '[[ $(wd ".disks[1].path") == "$disk_work/disk b" ]]'
check "disks get Data2 and Data3" '[[ $(wd ".disks[0].share") == "\\\\host.lan\\Data2" && $(wd ".disks[1].share") == "\\\\host.lan\\Data3" ]]'
check "compose untouched while off" 'cmp -s "$compose" "$work/compose-original"'
check "third disk is refused" '! "$tool" windows-disks add "$disk_work/disk-c" C 2>/dev/null && [[ $(wd ".disks | length") == 2 ]]'
check "re-adding a saved disk is allowed" '"$tool" windows-disks add "$disk_work/disk-a" DiskA'
check "re-adding keeps the disk in its place" '"$tool" windows-disks add "$disk_work/disk-a" DiskA && [[ $(wd ".disks[0].path") == "$disk_work/disk-a" ]]'
check "unsafe name characters are replaced" '"$tool" windows-disks add "$disk_work/disk-a" "a,b" && [[ $(wd ".disks[0].name") == a_b ]]'
"$tool" windows-disks remove "$disk_work/disk-a"
"$tool" windows-disks remove "$disk_work/disk b"
"$tool" windows-disks add "$disk_work/disk-a" DiskA
"$tool" windows-disks add "$disk_work/disk b" "Disk B"

check "rejects folders outside disk/home roots" '! "$tool" windows-disks add /etc X 2>/dev/null && ! "$tool" windows-disks add /tmp X 2>/dev/null'
check "rejects sharing /" '! "$tool" windows-disks add / X 2>/dev/null && ! "$tool" windows-disks add // X 2>/dev/null'
check "rejects colon paths" 'mkdir -p "$work/a:b" && ! "$tool" windows-disks add "$work/a:b" X 2>/dev/null'
check "rejects missing folder" '! "$tool" windows-disks add "$work/nope" X 2>/dev/null'

# On: both folders become /shared2 and /shared3 right after Omarchy's /shared.
"$tool" windows-disks enable
check "enable adds /shared2" 'grep -qxF "      - \"$disk_work/disk-a:/shared2\"" "$compose"'
check "enable adds /shared3" 'grep -qxF "      - \"$disk_work/disk b:/shared3\"" "$compose"'
check "shares sit right after /shared" '[[ $(grep -A1 ":/shared$" "$compose" | tail -n1) == *":/shared2\"" ]]'
check "Omarchy mounts kept" 'grep -q ":/storage$" "$compose" && [[ $(grep -c ":/shared$" "$compose") == 1 ]]'
check "compose mode kept" '[[ $(stat -c %a "$compose") == 640 ]]'
check "status reports applied" '[[ $(wd .applied) == true ]]'
check "summary counts disks" '[[ $(wd .summary) == "Comparte 2 discos" ]]'

# Letters: X and Y by default, changeable, never shared between disks or Z.
check "default letters are X and Y" '[[ $(wd ".disks[0].letter") == X && $(wd ".disks[1].letter") == Y ]]'
check "Windows folder has the scripts" '[[ -f $winfolder/omarchy-tool.ps1 && -f "$winfolder/Activar discos.cmd" && -f "$winfolder/Quitar discos.cmd" && -e $winfolder/.plugin-activo ]]'
printf 'X|\\\\host.lan\\Data2|DiskA\r\nY|\\\\host.lan\\Data3|Disk B\r\n' >"$work/discos-expected"
check "discos.txt lists letter, share and name" 'cmp -s "$winfolder/discos.txt" "$work/discos-expected"'
check "Windows scripts keep CRLF" 'file "$winfolder/Activar discos.cmd" | grep -q CRLF'
check "letter can be changed" '"$tool" windows-disks letter "$disk_work/disk-a" m && [[ $(wd ".disks[0].letter") == M ]] && grep -q "^M|" "$winfolder/discos.txt"'
check "letter Z is refused" '! "$tool" windows-disks letter "$disk_work/disk-a" Z 2>/dev/null'
check "a taken letter is refused" '! "$tool" windows-disks letter "$disk_work/disk-a" Y 2>/dev/null'
check "next skips the taken letter" '"$tool" windows-disks letter "$disk_work/disk-a" X && "$tool" windows-disks letter "$disk_work/disk-a" next && [[ $(wd ".disks[0].letter") == W ]]'
"$tool" windows-disks letter "$disk_work/disk-a" X
check "status says letters not set yet" '[[ $(wd .lettersSet) == false ]]'

before=$(md5sum <"$compose")
OMARCHY_TOOL_PRIV="false" "$tool" apply
check "apply does not rewrite when nothing changed" '[[ $(md5sum <"$compose") == "$before" ]]'

# Omarchy rewrote the compose (Windows reinstalled): apply puts the shares back.
cp "$work/compose-original" "$compose"
touch -d "+1 minute" "$compose"
check "status notices a rewritten compose" '[[ $(wd .applied) == false ]]'
"$tool" apply
check "apply re-adds shares after a rewrite" '[[ $(grep -c ":/shared[23]\"$" "$compose") == 2 ]]'

"$tool" windows-disks remove "$disk_work/disk-a"
check "removing a disk renumbers the rest" 'grep -qxF "      - \"$disk_work/disk b:/shared2\"" "$compose" && ! grep -q ":/shared3" "$compose"'
"$tool" windows-disks add "$disk_work/disk-a" DiskA

# Off: compose back to exactly what Omarchy wrote, our record gone.
touch "$winfolder/.letras-puestas"
check "status sees letters set in Windows" '[[ $(wd .lettersSet) == true ]]'
"$tool" windows-disks disable
check "disable restores the compose" 'cmp -s "$compose" "$work/compose-original"'
check "disable removes the record" '[[ ! -e $OMARCHY_TOOL_STATE_DIR/compose.applied ]]'
check "disable keeps disk choices" '[[ $(wd ".disks | length") == 2 ]]'
check "disable leaves only Quitar while Windows has letters" '[[ -f "$winfolder/Quitar discos.cmd" && -f $winfolder/omarchy-tool.ps1 && ! -e "$winfolder/Activar discos.cmd" && ! -e $winfolder/.plugin-activo ]]'
rm -f "$winfolder/.letras-puestas"
"$tool" apply
check "without letters in Windows the folder goes" '[[ ! -e $winfolder ]]'

# Disks saved before letters existed get distinct ones.
jq '.modules["windows-disks"].disks |= map(del(.letter))' "$OMARCHY_TOOL_CONFIG_DIR/config.json" >"$work/c.json" && mv "$work/c.json" "$OMARCHY_TOOL_CONFIG_DIR/config.json"
"$tool" apply
check "missing letters are filled in, distinct" '[[ $(wd ".disks[0].letter") == X && $(wd ".disks[1].letter") == Y ]]'

# A cancelled password prompt leaves things as they were and reports it.
check "failed privileged write is reported" '! OMARCHY_TOOL_PRIV="false" "$tool" windows-disks enable 2>/dev/null'
check "failed write changes nothing" 'cmp -s "$compose" "$work/compose-original" && [[ $(wd .applied) == false ]]'
"$tool" windows-disks disable

# The root writer refuses anything else, even when called directly.
check "writer refuses three folders" '! bash "$repo/bin/compose-edit.sh" --share "$disk_work/disk-a" --share "$disk_work/disk b" --share "$disk_work/disk-c" 2>/dev/null'
check "writer refuses dot-dot paths" '! bash "$repo/bin/compose-edit.sh" --share "/home/../etc" 2>/dev/null'
check "writer refuses quotes" 'mkdir -p "$work/q\"x" && ! bash "$repo/bin/compose-edit.sh" --share "$work/q\"x" 2>/dev/null'
check "writer refuses symlinked paths" 'ln -s "$work" "$disk_work/link" && ! bash "$repo/bin/compose-edit.sh" --share "$disk_work/link" 2>/dev/null'
check "add refuses symlinked paths" '! "$tool" windows-disks add "$disk_work/link" X 2>/dev/null'
check "writer left compose alone" 'cmp -s "$compose" "$work/compose-original"'

# v0.0.9-v0.0.18 kept the disk scripts right in Omarchy Tool: they move to Discos.
"$tool" windows-disks enable
mkdir -p "$winroot"; mv "$winfolder"/* "$winfolder"/.plugin-activo "$winroot/"; touch "$winroot/.letras-puestas"; rmdir "$winfolder"
"$tool" apply
check "old disk files move into Discos" '[[ -f "$winfolder/Activar discos.cmd" && -e $winfolder/.letras-puestas && ! -e "$winroot/Activar discos.cmd" && ! -e $winroot/.letras-puestas ]]'
rm -f "$winfolder/.letras-puestas"
"$tool" windows-disks disable
check "disks off with nothing else leaves no Omarchy Tool folder" '[[ ! -e $winroot ]]'

# Upgrade from the RDP versions: the Windows entry goes back to Omarchy.
mkdir -p "$OMARCHY_TOOL_STATE_DIR"
printf '#!/bin/bash\n' >"$OMARCHY_TOOL_STATE_DIR/windows-vm-launch"
echo "uwsm app -- omarchy-windows-vm launch" >"$OMARCHY_TOOL_STATE_DIR/windows-vm.exec"
sed -i "s|^Exec=.*|Exec=uwsm app -- \"$OMARCHY_TOOL_STATE_DIR/windows-vm-launch\"|" "$desktop"
"$tool" apply
check "old RDP launcher entry is restored" 'grep -qx "Exec=uwsm app -- omarchy-windows-vm launch" "$desktop"'
check "old RDP launcher is deleted" '[[ ! -e $OMARCHY_TOOL_STATE_DIR/windows-vm-launch && ! -e $OMARCHY_TOOL_STATE_DIR/windows-vm.exec ]]'
check "desktop lines kept" 'grep -qx "Icon=windows" "$desktop" && grep -qx "Name=Windows" "$desktop"'

# apply: application entry and uninstaller copy, without the old menu row.
rm -f -- "$app_entry"
"$tool" apply
check "apply repairs the application entry" '[[ -f $app_entry ]]'
check "apply installs the uninstaller" '[[ -x $OMARCHY_TOOL_STATE_DIR/uninstall.sh ]]'

# Uninstall with disks shared: compose, menu, state and config all go.
"$tool" usb-windows add 093a:822a && "$tool" usb-windows enable
"$tool" windows-disks enable
bash "$OMARCHY_TOOL_STATE_DIR/uninstall.sh" "$repo"
check "uninstaller is a no-op while plugin exists" '[[ -e $OMARCHY_TOOL_STATE_DIR/compose.applied ]] && grep -q ":/shared2" "$compose"'
mkdir -p "$OMARCHY_TOOL_PLUGINS_DIR/omarchy-tool"
printf '{"id": "omarchy-tool"}\n' >"$OMARCHY_TOOL_PLUGINS_DIR/omarchy-tool/manifest.json"
bash "$OMARCHY_TOOL_STATE_DIR/uninstall.sh" "$work/missing-plugin"
check "uninstaller is a no-op while another install exists (id change)" '[[ -e $OMARCHY_TOOL_STATE_DIR/compose.applied ]] && grep -q ":/shared2" "$compose"'
rm -rf "$OMARCHY_TOOL_PLUGINS_DIR"
bash "$OMARCHY_TOOL_STATE_DIR/uninstall.sh" "$work/missing-plugin"
check "uninstall restores the compose" 'cmp -s "$compose" "$work/compose-original"'
check "uninstall removes state and config" '[[ ! -e $OMARCHY_TOOL_STATE_DIR && ! -e $OMARCHY_TOOL_CONFIG_DIR ]]'
check "uninstall removes the Windows folder" '[[ ! -e $winfolder ]]'
check "uninstall removes the window rule and the shortcut" '[[ ! -e $OMARCHY_TOOL_HYPR_DIR/gfa-tool.lua && ! -e $OMARCHY_TOOL_HYPR_DIR/omarchy-tool.lua ]] && cmp -s "$OMARCHY_TOOL_HYPR_DIR/hyprland.lua" "$work/hyprland-original"'
check "uninstall leaves the menu as it was" 'cmp -s "$OMARCHY_TOOL_MENU_FILE" "$work/menu-original"'
check "uninstall removes the app entry and every old widget placement" \
  '[[ ! -e $app_entry && $(jq "[.bar.layout[][]? | select(.id == \"io.github.gsus67.omarchy-tool\")] | length" "$OMARCHY_TOOL_SHELL_JSON") == 0 && $(jq "[.plugins[]? | select(.id == \"io.github.gsus67.omarchy-tool\")] | length" "$OMARCHY_TOOL_SHELL_JSON") == 0 ]]'
check "uninstall preserves the shell configuration link and permissions without temporaries" \
  '[[ -L $OMARCHY_TOOL_SHELL_JSON && $(stat -c %a "$shell_target") == 640 ]] && ! compgen -G "$OMARCHY_TOOL_SHELL_JSON.*" >/dev/null'

# No VM installed: nothing to do, nothing written.
mv "$compose" "$work/compose-away"
check "status reports no VM" '[[ $(wd .vmInstalled) == false && $(wd .summary) == "Windows no está instalado" ]]'
check "without VM, enable is refused and apply succeeds" '! "$tool" windows-disks enable 2>/dev/null && "$tool" apply'
mv "$work/compose-away" "$compose"
rm -rf "$OMARCHY_TOOL_CONFIG_DIR" "$OMARCHY_TOOL_STATE_DIR"

# usb-windows: the switch prepares the VM (/dev/bus/usb); each device's own
# switch means "in Windows", applied live while a prepared Windows runs.
wu() { "$tool" status | jq -r ".modules[\"usb-windows\"]$1"; }
wui() { wu " | .candidates[] | select(.id == \"$1\") | .inWindows"; }
fake_bin2="$work/bin2"; mkdir -p "$fake_bin2"
printf '#!/bin/bash\necho "$*" >>"%s/notify2.log"\n' "$work" >"$fake_bin2/omarchy-notification-send"; chmod +x "$fake_bin2/omarchy-notification-send"
check "usb-windows starts off" '[[ $(wu .enabled) == false && $(wu .summary) == Desactivado ]]'
check "unnamed device gets its name from usb.ids" '[[ $(wu ".candidates[] | select(.id == \"8087:0033\") | .name") == "Intel Corp. AX211 Bluetooth" ]]'
check "lists USB devices, hubs left out" '[[ $(wu ".candidates | length") == 3 ]] && [[ $(wu ".candidates[] | select(.id == \"093a:822a\") | .name") == "GLORIOUS Model O 2 Wireless" ]]'
"$tool" usb-windows add 093A:822A
check "a device switch while off leaves the compose alone" 'cmp -s "$compose" "$work/compose-original"'
"$tool" usb-windows enable
check "enable leaves ARGUMENTS alone (nothing taken at boot)" 'grep -qxF "      ARGUMENTS: \"-rtc base=localtime,clock=host,driftfix=slew\"" "$compose"'
check "enable binds /dev/bus/usb live" 'grep -qxF "      - /dev/bus/usb:/dev/bus/usb # omarchy-tool" "$compose"'
check "enable allows USB devices that appear later" 'grep -B2 "^    volumes:$" "$compose" | grep -qxF "      - \"c 189:* rwm\" # omarchy-tool" && grep -qxF "    device_cgroup_rules: # omarchy-tool" "$compose"'
check "Omarchy mounts still counted right" '[[ $(grep -c ":/shared$" "$compose") == 1 && $(grep -c ":/storage$" "$compose") == 1 ]]'
check "old devices: copy from v0.0.12-v0.0.23 is dropped" 'sed -i "s|^      - /dev/net/tun$|&\n      - /dev/bus/usb # omarchy-tool|" "$compose" && bash "$repo/bin/compose-edit.sh" --usb-bus live && ! grep -qxF "      - /dev/bus/usb # omarchy-tool" "$compose" && [[ $(grep -c "/dev/bus/usb:/dev/bus/usb" "$compose") == 1 ]] && touch -d "+3 seconds" "$compose" && "$tool" apply'
check "usb status applied" '[[ $(wu .applied) == true && $(wu .summary) == "0 en Windows" ]]'
check "status tells the panel what to run" '[[ $(wu .watcher) == "$repo/bin/usb-watch.sh" && $(wu .requestFile) == "$usbfolder/.devolver-usb" ]]'
before=$(md5sum <"$compose")
"$tool" usb-windows remove 093a:822a
"$tool" usb-windows add 093a:822a
check "device switches never touch the compose" '[[ $(md5sum <"$compose") == "$before" ]]'

# Disks and USB live side by side; one change never drops the other.
"$tool" windows-disks add "$disk_work/disk-a" DiskA
"$tool" windows-disks enable
check "disks and usb together" 'grep -q ":/shared2\"$" "$compose" && grep -q "/dev/bus/usb:/dev/bus/usb # omarchy-tool" "$compose"'
check "both modules report applied" '[[ $(wu .applied) == true && $(wd .applied) == true ]]'
"$tool" usb-windows disable
check "usb off keeps the disks" 'grep -q ":/shared2\"$" "$compose" && ! grep -q "/dev/bus/usb" "$compose"'
"$tool" usb-windows enable
"$tool" windows-disks disable
check "disks off keeps usb" '! grep -q ":/shared2" "$compose" && grep -q "/dev/bus/usb" "$compose"'
check "editor still writes boot devices with ids" 'bash "$repo/bin/compose-edit.sh" --usb 093a:822a && touch -d "+3 seconds" "$compose" && grep -q "driftfix=slew -device usb-host,id=omt093a822a,vendorid=0x093a,productid=0x822a\"" "$compose" && "$tool" apply && ! grep -q usb-host "$compose"'

# Live: Windows running and prepared (privileged helper stubbed with "echo").
export OMARCHY_TOOL_VM_STARTED=$(( $(stat -c %Y "$compose") + 5 ))
check "no VM running: sync-live does nothing" 'OMARCHY_TOOL_VM_PID= OMARCHY_TOOL_PRIV=false "$tool" usb-windows sync-live'
check "VM running and prepared" '[[ $(OMARCHY_TOOL_VM_PID=4242 wu .vmRunning) == true && $(OMARCHY_TOOL_VM_PID=4242 wu .liveReady) == true ]]'
check "Windows opening: switched-on devices go over" '[[ $(OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_PRIV=echo PATH="$fake_bin2:$PATH" "$tool" usb-windows sync-live) == *"root.sh usb-live attach 093a:822a" ]]'
check "and say how to get them back" 'grep -q "SUPER + ALT + U" "$work/notify2.log"'
check "status: in Windows" '[[ $(OMARCHY_TOOL_VM_PID=4242 wui 093a:822a) == true && $(OMARCHY_TOOL_VM_PID=4242 wu .summary) == "1 en Windows" ]]'
check "sync-live again: nothing to do" '[[ -z $(OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_PRIV=echo "$tool" usb-windows sync-live) ]]'
check "unplugged devices are not attached" '[[ $(OMARCHY_TOOL_VM_PID=4242 "$tool" usb-windows add aaaa:0009 && echo ok) == ok ]] && [[ $(OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_PRIV=echo "$tool" usb-windows sync-live) != *aaaa* ]] && "$tool" usb-windows remove aaaa:0009'
check "switch off while open: back to Linux at once" '[[ $(OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_PRIV=echo "$tool" usb-windows remove 093a:822a) == *"root.sh usb-live detach 093a:822a" ]] && [[ $(OMARCHY_TOOL_VM_PID=4242 wui 093a:822a) == false ]]'
check "switch on while open: to Windows at once" '[[ $(OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_PRIV=echo "$tool" usb-windows add 093a:822a) == *"root.sh usb-live attach 093a:822a" ]]'
check "a cancelled password is reported and remembered as not moved" '"$tool" usb-windows remove 093a:822a >/dev/null 2>&1; OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_PRIV=false "$tool" usb-windows remove 093a:822a 2>/dev/null; [[ $(OMARCHY_TOOL_VM_PID=4242 wui 093a:822a) == true ]]'
OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_PRIV=true "$tool" usb-windows add 093a:822a
check "a new VM run starts with devices in Linux" '[[ $(OMARCHY_TOOL_VM_PID=5151 wui 093a:822a) == false ]]'
check "VM started before preparing is not ready" '[[ $(OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_VM_STARTED=1 wu .liveReady) == false ]] && [[ -z $(OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_VM_STARTED=1 OMARCHY_TOOL_PRIV=echo "$tool" usb-windows sync-live) ]]'
check "live helper refuses bad ids" '! bash "$repo/bin/usb-live.sh" attach "093a:822a;x" 2>/dev/null'

# SUPER+ALT+U / "Devolver periféricos a Linux": everything back, switches off.
# shellcheck disable=SC2034 # Read by check through eval.
keys="$OMARCHY_TOOL_HYPR_DIR/gfa-tool.lua"
check "the shortcut exists while the feature is on" 'grep -q "^o.bind(\"SUPER + ALT + U\", \"Devolver periféricos a Linux\", .*usb-windows move linux --all\", { dont_inhibit = true })$" "$keys"'
check "offline apply restores the shortcut and window rule" \
  'rm -- "$keys" && env -u HYPRLAND_INSTANCE_SIGNATURE "$tool" apply && grep -Fq "SUPER + ALT + U" "$keys" && grep -Fq "hl.window_rule" "$keys" && [[ $(grep -c "gfa-tool.lua" "$OMARCHY_TOOL_HYPR_DIR/hyprland.lua") == 1 ]]'
OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_PRIV=true "$tool" usb-windows add 1b1c:2b0d
check "--all gives every device back in one call" '[[ $(OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_PRIV=echo PATH="$fake_bin2:$PATH" "$tool" usb-windows move linux --all) == *"root.sh usb-live detach 093a:822a 1b1c:2b0d" ]] && grep -q "Periféricos devueltos a Linux" "$work/notify2.log"'
check "--all switches those devices off" '[[ $(wu ".devices | length") == 0 && $(OMARCHY_TOOL_VM_PID=4242 wu ".inWindows | length") == 0 ]]'
check "--all with nothing in Windows just says so" 'OMARCHY_TOOL_VM_PID=4242 PATH="$fake_bin2:$PATH" "$tool" usb-windows move linux --all && grep -q "Nada que devolver" "$work/notify2.log"'
check "Windows gets the return file" '[[ -f "$usbfolder/Devolver periféricos a Linux.cmd" ]] && file "$usbfolder/Devolver periféricos a Linux.cmd" | grep -q CRLF'
OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_PRIV=true "$tool" usb-windows add 093a:822a
touch "$usbfolder/.devolver-usb"
check "a request from Windows gives everything back" '[[ $(OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_PRIV=echo "$tool" usb-windows check-request) == *"detach 093a:822a" ]] && [[ ! -e $usbfolder/.devolver-usb && $(wu ".devices | length") == 0 ]]'
check "no request: check-request does nothing" '"$tool" usb-windows check-request'
check "watcher reports pid and request" '[[ $(bash "$repo/bin/usb-watch.sh" "$usbfolder/.devolver-usb") == "pid="*" request=0" ]] && touch "$usbfolder/.devolver-usb" && [[ $(bash "$repo/bin/usb-watch.sh" "$usbfolder/.devolver-usb") == *"request=1" ]] && rm "$usbfolder/.devolver-usb"'
# "Abrir Windows con mi ratón": Windows on its own screen (fake Omarchy tools).
fake_bin3="$work/bin3"; mkdir -p "$fake_bin3"
printf '#!/bin/bash\necho "vm $* path=$PATH" >>"%s/vm.log"\n' "$work" >"$fake_bin3/omarchy-windows-vm"
printf '#!/bin/bash\necho "webapp $*" >>"%s/vm.log"\n' "$work" >"$fake_bin3/omarchy-launch-webapp"
chmod +x "$fake_bin3"/*
check "refused while the normal Windows window is open" '! OMARCHY_TOOL_RDP_OPEN=1 PATH="$fake_bin3:$fake_bin2:$PATH" "$tool" usb-windows console-open 2>/dev/null && [[ ! -e $work/vm.log ]]'
# A credentials file must never reach the viewer's URL (command lines are public).
creds_home="$work/creds-home"; mkdir -p "$creds_home/.config/windows"
printf 'USERNAME=docker\nPASSWORD=s3cret\n' >"$creds_home/.config/windows/credentials"
HOME="$creds_home" OMARCHY_TOOL_RDP_OPEN=0 PATH="$fake_bin3:$fake_bin2:$PATH" "$tool" usb-windows console-open; wait_for "$work/vm.log" "^webapp "
check "starts Windows kept alive, without the remote window" 'grep -q "^vm launch --keep-alive path=$repo/bin/no-rdp:" "$work/vm.log"'
check "opens the Windows screen fitted to the window" 'grep -q "^webapp http://127.0.0.1:8006/?resize=scale$" "$work/vm.log"'
check "the Windows password never goes in the URL" '! grep -q "s3cret" "$work/vm.log"'
check "no-op RDP shim exits cleanly" 'bash "$repo/bin/no-rdp/xfreerdp3" /v:x'
rm -f "$work/vm.log"
OMARCHY_TOOL_VM_PID=4242 OMARCHY_TOOL_RDP_OPEN=0 PATH="$fake_bin3:$fake_bin2:$PATH" "$tool" usb-windows console-open; wait_for "$work/vm.log" "^webapp "
check "already running: only opens the screen" '! grep -q "^vm " "$work/vm.log" && grep -q "^webapp " "$work/vm.log"'
check "Apagar Windows stops the VM" 'PATH="$fake_bin3:$PATH" "$tool" usb-windows console-close && grep -q "^vm stop" "$work/vm.log"'
check "status says whether the remote window is open" '[[ $(OMARCHY_TOOL_RDP_OPEN=1 wu .rdpOpen) == true && $(OMARCHY_TOOL_RDP_OPEN=0 wu .rdpOpen) == false ]]'
check "fifth usb device is refused" '"$tool" usb-windows add aaaa:0001 && "$tool" usb-windows add aaaa:0002 && "$tool" usb-windows add aaaa:0003 && "$tool" usb-windows add aaaa:0004 && ! "$tool" usb-windows add aaaa:0005 2>/dev/null'
env -u HYPRLAND_INSTANCE_SIGNATURE "$tool" usb-windows disable
unset OMARCHY_TOOL_VM_STARTED
check "offline disable removes the shortcut and keeps the window rule" '! grep -q "SUPER + ALT + U" "$keys" && grep -q "title = \"^GFA Tool\$\" }, float = true, size = { 560, 720 }" "$keys" && [[ $(grep -c "gfa-tool.lua" "$OMARCHY_TOOL_HYPR_DIR/hyprland.lua") == 1 ]]'
check "disable removes the Periféricos folder" '[[ ! -e $usbfolder ]]'
check "all off restores the compose" 'cmp -s "$compose" "$work/compose-original" && [[ ! -e $OMARCHY_TOOL_STATE_DIR/compose.applied ]]'
check "editor refuses bad usb ids" '! bash "$repo/bin/compose-edit.sh" --usb "1b1c:2b0d,x" 2>/dev/null && cmp -s "$compose" "$work/compose-original"'
check "editor removes usb-host without id (v0.0.12)" 'sed -i "s|driftfix=slew\"|driftfix=slew -device usb-host,vendorid=0x093a,productid=0x822a\"|" "$compose" && bash "$repo/bin/compose-edit.sh" && cmp -s "$compose" "$work/compose-original"'

# Upgrade from v0.0.7-v0.0.10: their record moves into compose.applied.
"$tool" windows-disks enable
mv "$OMARCHY_TOOL_STATE_DIR/compose.applied" "$work/rec"
{ head -n1 "$work/rec"; sed -n "s/^--share //p" "$work/rec"; } >"$OMARCHY_TOOL_STATE_DIR/windows-disks.applied"
touch "$OMARCHY_TOOL_STATE_DIR/compose-shares.sh"
before=$(md5sum <"$compose")
OMARCHY_TOOL_PRIV="false" "$tool" apply
check "old record is migrated without rewriting" '[[ $(md5sum <"$compose") == "$before" ]] && [[ -f $OMARCHY_TOOL_STATE_DIR/compose.applied && ! -e $OMARCHY_TOOL_STATE_DIR/windows-disks.applied && ! -e $OMARCHY_TOOL_STATE_DIR/compose-shares.sh ]]'
"$tool" windows-disks disable
rm -rf "$OMARCHY_TOOL_CONFIG_DIR" "$OMARCHY_TOOL_STATE_DIR"
cp "$work/compose-original" "$compose"

# web-devices: browser (WebHID) access to chosen USB devices via a udev rule.
wv() { "$tool" status | jq -r ".modules[\"web-devices\"]$1"; }
check "web-devices starts off" '[[ $(wv .enabled) == false && $(wv .summary) == Desactivado ]]'
check "lists connected USB devices once each" '[[ $(wv ".candidates | length") == 2 ]] && [[ $(wv ".candidates[] | select(.id == \"1b1c:2b0d\") | .name") == "Corsair CORSAIR VANGUARD 96 Keyboard" ]]'
check "bluetooth HID is not listed" '[[ $(wv " | [.candidates[] | select(.id == \"046d:b023\")] | length") == 0 ]]'
"$tool" web-devices add 1B1C:2B0D
check "adding while off writes no rule" '[[ ! -e $OMARCHY_TOOL_UDEV_RULES ]] && [[ $(wv ".devices[0].name") == "Corsair CORSAIR VANGUARD 96 Keyboard" ]]'
"$tool" web-devices enable
check "enable writes a uaccess rule" 'grep -qxF "SUBSYSTEM==\"hidraw\", ATTRS{idVendor}==\"1b1c\", ATTRS{idProduct}==\"2b0d\", TAG+=\"uaccess\"" "$OMARCHY_TOOL_UDEV_RULES"'
check "status reports applied" '[[ $(wv .applied) == true && $(wv ".devices[0].connected") == true && $(wv .summary) == "1 con acceso" ]]'
"$tool" web-devices add 093a:822a
check "second device gets its own line" '[[ $(grep -c uaccess "$OMARCHY_TOOL_UDEV_RULES") == 2 ]]'
# shellcheck disable=SC2034 # Read by check through eval.
before=$(md5sum <"$OMARCHY_TOOL_UDEV_RULES")
OMARCHY_TOOL_PRIV="false" "$tool" apply
check "apply leaves an up-to-date rule alone" '[[ $(md5sum <"$OMARCHY_TOOL_UDEV_RULES") == "$before" ]]'
check "bad ids are refused" '! "$tool" web-devices add "1b1c:2b0d\"" 2>/dev/null && ! bash "$repo/bin/udev-webhid.sh" "../x" 2>/dev/null'
"$tool" web-devices remove 093a:822a
check "remove drops its line" '[[ $(grep -c uaccess "$OMARCHY_TOOL_UDEV_RULES") == 1 ]]'
"$tool" web-devices disable
check "disable deletes the rule file" '[[ ! -e $OMARCHY_TOOL_UDEV_RULES ]] && [[ $(wv ".devices | length") == 1 ]]'
"$tool" web-devices enable
bash "$OMARCHY_TOOL_STATE_DIR/uninstall.sh" "$work/missing-plugin"
check "uninstall deletes the rule file" '[[ ! -e $OMARCHY_TOOL_UDEV_RULES ]]'
rm -rf "$OMARCHY_TOOL_CONFIG_DIR" "$OMARCHY_TOOL_STATE_DIR"

# exe-icons: a system-visible thumbnailer, user registration and owned package.
ei() { "$tool" status | jq -r ".modules[\"exe-icons\"]$1"; }
exe="$OMARCHY_TOOL_EXE_BIN_DIR/omarchy-tool-exe-thumbnailer"
entry="$OMARCHY_TOOL_THUMBNAILERS_DIR/omarchy-tool-exe.thumbnailer"
export OMARCHY_TOOL_TEST_ICOUTILS="$work/icoutils-present"
export OMARCHY_TOOL_TEST_PACMAN_LOG="$work/pacman.log"
cat >"$work/quiet-bin/pacman" <<'FAKE'
#!/bin/bash
case "$*" in
  '-Q icoutils')
    if [[ -e $OMARCHY_TOOL_TEST_ICOUTILS ]]; then exit 0; fi
    printf "error: package 'icoutils' was not found\n" >&2
    exit 1 ;;
  '-S --needed --noconfirm icoutils')
    [[ ${OMARCHY_TOOL_TEST_PACMAN_FAIL:-} != install ]] || exit 1
    # Another process installed it after Tool looked.
    if [[ ${OMARCHY_TOOL_TEST_PACMAN_FAIL:-} == race ]]; then
      touch "$OMARCHY_TOOL_TEST_ICOUTILS"
      printf 'warning: icoutils-1.0-1 is up to date -- skipping\n' >&2
      printf ' there is nothing to do\n'
      exit 0
    fi
    echo "$*" >>"$OMARCHY_TOOL_TEST_PACMAN_LOG"
    touch "$OMARCHY_TOOL_TEST_ICOUTILS" ;;
  '-R --noconfirm icoutils')
    [[ ${OMARCHY_TOOL_TEST_PACMAN_FAIL:-} != remove ]] || exit 1
    echo "$*" >>"$OMARCHY_TOOL_TEST_PACMAN_LOG"
    rm -f "$OMARCHY_TOOL_TEST_ICOUTILS" ;;
  *) exit 1 ;;
esac
FAKE
chmod +x "$work/quiet-bin/pacman"
check "exe-icons is registered and starts off, applied" '"$tool" modules | grep -x exe-icons >/dev/null && [[ $(ei .enabled) == false && $(ei .applied) == true && $(ei .summary) == Desactivado ]]'
check "exe-icons cancelled install is reported and changes nothing" '! OMARCHY_TOOL_PRIV=false "$tool" exe-icons enable 2>/dev/null && [[ ! -e $exe && ! -e $entry && ! -e $OMARCHY_TOOL_TEST_ICOUTILS && $(ei .applied) == false ]]'
check "exe-icons package failure leaves no ownership claim or registration" '! OMARCHY_TOOL_TEST_PACMAN_FAIL=install "$tool" exe-icons enable 2>/dev/null && [[ ! -e $exe && ! -e $entry && ! -e $OMARCHY_TOOL_STATE_DIR/exe-icons.icoutils-installed ]]'

# Real PNG chunks: match only Thumb::URI, not another key or arbitrary bytes.
cache="$XDG_CACHE_HOME/thumbnails"
# shellcheck disable=SC2034 # Read by check through eval.
failcache="$cache/fail/gnome-thumbnail-factory"
export OMARCHY_TOOL_TEST_CACHE="$cache"
python3 - <<'PY'
from pathlib import Path
import os
import struct
import zlib
root = Path(os.environ['OMARCHY_TOOL_TEST_CACHE'])
fail = root / 'fail/gnome-thumbnail-factory'
fail.mkdir(parents=True)
def chunk(kind, data):
    return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
def png(path, uri, key=b'Thumb::URI'):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>2I5B', 1, 1, 8, 6, 0, 0, 0))
                     + chunk(b'tEXt', b'Comment\0file:///decoy.exe')
                     + chunk(b'tEXt', key + b'\0' + uri)
                     + chunk(b'IDAT', zlib.compress(b'\0\0\0\0\0')) + chunk(b'IEND', b''))
for name, uri in [('exe', b'file:///space%20name.EXE'), ('msi', b'file:///setup.mSi'),
                  ('dll', b'file:///lib.DLL'), ('text', b'file:///notes.txt'),
                  ('suffix', b'file:///program.exe.png'), ('query', b'file:///notes?file=.txt')]:
    png(fail / (name + '.png'), uri)
png(fail / 'other-key.png', b'file:///app.exe', b'Other::URI')
png(root / 'normal/keep.png', b'file:///app.exe')
png(root / 'large/keep.png', b'file:///app.msi')
png(root / 'fail/other-factory/keep.png', b'file:///app.dll')
(fail / 'not-png.png').write_bytes(b'Thumb::URI\0file:///app.exe')
(fail / 'truncated.png').write_bytes(b'\x89PNG\r\n\x1a\n\0\0')
(fail / 'link.png').symlink_to(root / 'normal/keep.png')
PY
export OMARCHY_TOOL_TEST_PRIV_LOG="$work/exe-priv.log"
"$tool" apply
check "exe-icons installs the exact executable with mode 0755" 'cmp -s "$repo/bin/exe-thumbnailer" "$exe" && [[ $(stat -c %a "$exe") == 755 && $(stat -c %u "$exe") == "$EUID" ]]'
check "exe-icons uses one privileged install, including the missing package" '[[ $(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG") == 1 ]] && grep -qx -- "-S --needed --noconfirm icoutils" "$OMARCHY_TOOL_TEST_PACMAN_LOG" && [[ -f $OMARCHY_TOOL_STATE_DIR/exe-icons.icoutils-installed ]]'
check "exe-icons registration points to the system copy and all four MIME types" 'grep -qxF "TryExec=$exe" "$entry" && grep -qxF "Exec=$exe %i %o %s" "$entry" && grep -qxF "MimeType=application/x-ms-dos-executable;application/vnd.microsoft.portable-executable;application/x-msdownload;application/x-msi;" "$entry"'
check "exe-icons enabled status is applied" '[[ $(ei .enabled) == true && $(ei .applied) == true && $(ei .summary) == Activado ]]'
check "exe-icons clears only failed EXE/MSI/DLL thumbnails, ignoring case" '[[ ! -e $failcache/exe.png && ! -e $failcache/msi.png && ! -e $failcache/dll.png && -f $failcache/text.png && -f $failcache/suffix.png && -f $failcache/query.png && -f $failcache/other-key.png && -f $failcache/not-png.png && -f $failcache/truncated.png && -L $failcache/link.png && -f $cache/normal/keep.png && -f $cache/large/keep.png && -f $cache/fail/other-factory/keep.png ]]'
check "exe-icons repeated apply requires no privilege" 'OMARCHY_TOOL_PRIV=false "$tool" apply && [[ $(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG") == 1 && $(wc -l <"$OMARCHY_TOOL_TEST_PACMAN_LOG") == 1 ]]'
rm -f "$entry"
check "exe-icons repairs user registration without privilege" 'OMARCHY_TOOL_PRIV=false "$tool" exe-icons apply && [[ -f $entry ]]'
printf '# changed\n' >>"$exe"
check "exe-icons detects changed system content" '[[ $(ei .applied) == false ]]'
"$tool" exe-icons apply
check "exe-icons repairs changed content and remembers package ownership" 'cmp -s "$repo/bin/exe-thumbnailer" "$exe" && [[ -f $OMARCHY_TOOL_STATE_DIR/exe-icons.icoutils-installed && $(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG") == 2 && $(wc -l <"$OMARCHY_TOOL_TEST_PACMAN_LOG") == 1 ]]'
chmod 0644 "$exe"
check "exe-icons detects non-executable permissions" '[[ $(ei .applied) == false ]]'
"$tool" exe-icons apply

# The extractor preserves paths with spaces, chooses the largest output and
# cleans its temporary directory on both success and extraction failure.
mkdir -p "$work/icon-bin" "$work/icon-tmp"
cat >"$work/icon-bin/wrestool" <<'FAKE'
#!/bin/bash
[[ $1 == -x && $2 == --type=14 && $3 == -- && -f $4 ]] || exit 1
[[ ${OMARCHY_TOOL_TEST_EXTRACT_FAIL:-} != true ]] || exit 1
printf 'icon resource'
FAKE
cat >"$work/icon-bin/icotool" <<'FAKE'
#!/bin/bash
[[ $1 == -x && $2 == -o && $4 == -- && -s $5 ]] || exit 1
[[ ${OMARCHY_TOOL_TEST_NO_PNG:-} != true ]] || exit 0
printf tiny >"$3/small.png"
printf 'the largest icon image' >"$3/large icon.png"
FAKE
chmod +x "$work/icon-bin/"*
touch "$work/program name.exe"
check "exe-thumbnailer copies the largest PNG and cleans temporary files" 'TMPDIR="$work/icon-tmp" PATH="$work/icon-bin:$PATH" "$repo/bin/exe-thumbnailer" "$work/program name.exe" "$work/output icon.png" 128 && [[ $(cat "$work/output icon.png") == "the largest icon image" && -z $(ls -A "$work/icon-tmp") ]]'
check "exe-thumbnailer cleans up after extraction failure" '! OMARCHY_TOOL_TEST_EXTRACT_FAIL=true TMPDIR="$work/icon-tmp" PATH="$work/icon-bin:$PATH" "$repo/bin/exe-thumbnailer" "$work/program name.exe" "$work/no-output.png" && [[ ! -e $work/no-output.png && -z $(ls -A "$work/icon-tmp") ]]'
check "exe-thumbnailer fails cleanly if no PNG was extracted" '! OMARCHY_TOOL_TEST_NO_PNG=true TMPDIR="$work/icon-tmp" PATH="$work/icon-bin:$PATH" "$repo/bin/exe-thumbnailer" "$work/program name.exe" "$work/no-output.png" && [[ ! -e $work/no-output.png && -z $(ls -A "$work/icon-tmp") ]]'

check "exe-icons cancelled removal preserves files and ownership" '! OMARCHY_TOOL_PRIV=false "$tool" exe-icons disable 2>/dev/null && [[ -f $exe && -f $entry && -f $OMARCHY_TOOL_STATE_DIR/exe-icons.icoutils-installed && $(ei .applied) == false ]]'
priv_before=$(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG")
"$tool" exe-icons apply
check "exe-icons removes its files and package in one privileged run" '[[ $(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG") == $((priv_before + 1)) && ! -e $exe && ! -e $entry && ! -e $OMARCHY_TOOL_TEST_ICOUTILS && ! -e $OMARCHY_TOOL_STATE_DIR/exe-icons.icoutils-installed && ! -e $OMARCHY_TOOL_STATE_DIR/exe-icons.sh && ! -e $OMARCHY_TOOL_STATE_DIR/exe-thumbnailer ]] && grep -qx -- "-R --noconfirm icoutils" "$OMARCHY_TOOL_TEST_PACMAN_LOG"'
check "exe-icons repeated removal requires no privilege" 'OMARCHY_TOOL_PRIV=false "$tool" exe-icons disable && [[ $(ei .applied) == true ]]'

touch "$OMARCHY_TOOL_TEST_ICOUTILS"
"$tool" exe-icons enable
check "exe-icons does not claim a pre-existing package" '[[ ! -e $OMARCHY_TOOL_STATE_DIR/exe-icons.icoutils-installed ]]'
"$tool" exe-icons disable
check "exe-icons leaves a pre-existing package installed" '[[ -e $OMARCHY_TOOL_TEST_ICOUTILS ]]'
rm -f "$OMARCHY_TOOL_TEST_ICOUTILS"
check "exe-icons does not claim a package another process installs meanwhile" 'OMARCHY_TOOL_TEST_PACMAN_FAIL=race "$tool" exe-icons enable >/dev/null 2>&1 && [[ $(ei .applied) == true && ! -e $OMARCHY_TOOL_STATE_DIR/exe-icons.icoutils-installed ]] && "$tool" exe-icons disable && [[ -e $OMARCHY_TOOL_TEST_ICOUTILS ]]'

# Original manual setup, deliberately byte-for-byte identical to the supplied
# references. Modified or incomplete installations must never be adopted.
legacy_exe="$OMARCHY_TOOL_EXE_BIN_DIR/exe-thumbnailer"
legacy_entry="$OMARCHY_TOOL_THUMBNAILERS_DIR/exe.thumbnailer"
cat >"$legacy_exe" <<'LEGACY'
#!/bin/sh
# exe-thumbnailer <entrada.exe> <salida.png> [tamaño]
d=$(mktemp -d) || exit 1
trap 'rm -rf "$d"' EXIT
wrestool -x --type=14 "$1" > "$d/i.ico" 2>/dev/null || exit 1
[ -s "$d/i.ico" ] || exit 1
icotool -x -o "$d" "$d/i.ico" 2>/dev/null || exit 1
f=$(ls -S "$d"/*.png 2>/dev/null | head -n1)
[ -n "$f" ] && cp "$f" "$2"
LEGACY
# The entry's own lines vary per PC (e.g. a user's path); what identifies it
# is the Exec line running the legacy script.
cat >"$legacy_entry" <<LEGACY
[Thumbnailer Entry]
TryExec=$legacy_exe
Exec=$legacy_exe %i %o %s
MimeType=application/x-ms-dos-executable;application/vnd.microsoft.portable-executable;application/x-msdownload;
LEGACY
cp "$legacy_exe" "$work/legacy-original"
check "exe-icons recognizes only the exact legacy pair" '"$tool" exe-icons adoptable'
printf '# edited\n' >>"$legacy_exe"
check "exe-icons refuses to adopt an edited manual script" '! "$tool" exe-icons adoptable'
"$tool" exe-icons enable
check "exe-icons keeps an edited manual installation" '[[ -f $legacy_exe && -f $legacy_entry ]]'
"$tool" exe-icons disable
cp "$work/legacy-original" "$legacy_exe"
cp "$legacy_entry" "$work/legacy-entry"
sed -i 's|^Exec=.*|Exec=/opt/other-thumbnailer %i %o %s|' "$legacy_entry"
check "exe-icons refuses to adopt a registration for another program" '! "$tool" exe-icons adoptable'
cp "$work/legacy-entry" "$legacy_entry"
priv_before=$(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG")
"$tool" exe-icons enable
check "exe-icons adopts both manual files in the single install prompt" '[[ ! -e $legacy_exe && ! -e $legacy_entry && -f $exe && -f $entry && $(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG") == $((priv_before + 1)) ]]'
check "exe-icons adopted install is idempotent without privilege" 'OMARCHY_TOOL_PRIV=false "$tool" apply'
"$tool" exe-icons disable
check "exe-icons adoption keeps pre-existing icoutils on removal" '[[ -f $OMARCHY_TOOL_TEST_ICOUTILS && ! -e $exe && ! -e $entry ]]'

rm -f "$OMARCHY_TOOL_TEST_ICOUTILS"
"$tool" exe-icons enable
check "exe-icons package removal failure retains ownership for retry" '! OMARCHY_TOOL_TEST_PACMAN_FAIL=remove "$tool" exe-icons disable 2>/dev/null && [[ -f $OMARCHY_TOOL_STATE_DIR/exe-icons.icoutils-installed && -f $OMARCHY_TOOL_TEST_ICOUTILS ]]'
"$tool" exe-icons apply
check "exe-icons retries package removal even when the executable is gone" '[[ ! -e $OMARCHY_TOOL_TEST_ICOUTILS && ! -e $OMARCHY_TOOL_STATE_DIR/exe-icons.icoutils-installed && ! -e $entry ]]'
"$tool" exe-icons enable
"$tool" apply
check "exe-icons uninstall cancellation retains state for retry" '! OMARCHY_TOOL_PRIV=false bash "$OMARCHY_TOOL_STATE_DIR/uninstall.sh" "$work/missing-plugin" && [[ -f $OMARCHY_TOOL_STATE_DIR/exe-icons.icoutils-installed && -f $exe ]]'
priv_before=$(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG")
bash "$OMARCHY_TOOL_STATE_DIR/uninstall.sh" "$work/missing-plugin"
check "exe-icons copied uninstaller removes system, user, package and module state" '[[ $(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG") == $((priv_before + 1)) && ! -e $exe && ! -e $entry && ! -e $OMARCHY_TOOL_TEST_ICOUTILS && ! -e $OMARCHY_TOOL_STATE_DIR && ! -e $OMARCHY_TOOL_CONFIG_DIR ]]'
check "exe-icons uninstall is idempotent without privilege" 'OMARCHY_TOOL_PRIV=false bash "$repo/bin/uninstall.sh" "$work/missing-plugin"'
export OMARCHY_TOOL_TEST_PRIV_LOG="$work/default-priv.log"

# Extras' Proton module uses the same throwaway session and check helpers.
# shellcheck source=tests/exe-proton.sh
source "$repo/tests/exe-proton.sh"
# Extras' network IP module, with a fake nmcli.
# shellcheck source=tests/network-ip.sh
source "$repo/tests/network-ip.sh"
# Extras' cleanup page, with fake system commands and folders.
# shellcheck source=tests/cleanup.sh
source "$repo/tests/cleanup.sh"
# Distribution detection from fake os-release files, and Fedora's commands.
# shellcheck source=tests/distro.sh
source "$repo/tests/distro.sh"
# .exe icons and Proton on Fedora, with fake dnf and rpm.
# shellcheck source=tests/exe-fedora.sh
source "$repo/tests/exe-fedora.sh"
# The SSH port module, with fake systemctl, ss, sshd and firewalls.
# shellcheck source=tests/ssh-port.sh
source "$repo/tests/ssh-port.sh"

# self-update from an install under Omarchy's plugin folder: a newer commit
# on the remote gets pulled through Omarchy's updater; an up-to-date one
# doesn't call it. Use a complete remote so a shallow PR checkout cannot
# introduce a second shallow boundary when the remote advances to a merge.
check "self-update skips a dev checkout" '"$tool" self-update'
fake_bin="$work/bin"
mkdir -p "$fake_bin"
xdg="$work/xdg"
upstream="$work/update-source"
git init -q --template= --initial-branch=main "$upstream" &&
  git -C "$upstream" config user.name 'GFA Tool tests' &&
  git -C "$upstream" config user.email 'tests@example.invalid' &&
  git -C "$upstream" config commit.gpgSign false &&
  cp -a -- "$repo"/{bin,i18n} "$upstream/" &&
  jq '.version = "1.2.3"' "$repo/manifest.json" >"$upstream/manifest.json" &&
  git -C "$upstream" add . &&
  git -C "$upstream" commit -qm 'Installed version' &&
  git clone -q "$upstream" "$xdg/omarchy/plugins/io.github.gsus67.omarchy-tool" || exit 1
printf '#!/bin/bash\necho called >>"%s/updater.log"\ngit -C "%s" merge -q --ff-only "@{upstream}"\n' "$work" "$xdg/omarchy/plugins/io.github.gsus67.omarchy-tool" >"$fake_bin/omarchy-plugin-update"
printf '#!/bin/bash\necho "$@" >>"%s/notify.log"\n' "$work" >"$fake_bin/omarchy-notification-send"
chmod +x "$fake_bin/omarchy-plugin-update" "$fake_bin/omarchy-notification-send"
installed="$xdg/omarchy/plugins/io.github.gsus67.omarchy-tool/bin/gfa-tool"
XDG_CONFIG_HOME="$xdg" XDG_RUNTIME_DIR="$work" PATH="$fake_bin:$PATH" "$installed" self-update
check "self-update does nothing when up to date" '[[ ! -e $work/updater.log ]]'
jq '.version = "1.2.4"' "$repo/manifest.json" >"$upstream/manifest.json" &&
  git -C "$upstream" commit -qam 'New version' || exit 1
# check reads this variable when it evaluates the assertion below.
# shellcheck disable=SC2034
newer=$(git -C "$upstream" rev-parse HEAD) || exit 1
XDG_CONFIG_HOME="$xdg" XDG_RUNTIME_DIR="$work" PATH="$fake_bin:$PATH" "$installed" self-update
check "self-update pulls a newer version" '[[ $(git -C "$xdg/omarchy/plugins/io.github.gsus67.omarchy-tool" rev-parse HEAD) == "$newer" ]]'
check "self-update notifies" 'grep -q "GFA Tool actualizado.*1\.2\.4" "$work/notify.log"'

# plugins: lists installed third-party plugins except GFA Tool, and turns
# them on/off through `omarchy plugin`, keeping a widget's place in the bar.
pl() { "$tool" status | jq -r ".modules.plugins$1"; }
check "plugins: built-ins and itself are not listed" '[[ $(pl " | [.plugins[].id] | join(\",\")") == "acme.bar,acme.dock,acme.weather" ]]'
check "plugins: has no feature switch" '[[ $(pl .enabled) == true ]] && ! "$tool" plugins enable 2>/dev/null'
check "plugins: summary counts active ones" '[[ $(pl .summary) == "1 de 3 activos" ]]'
check "plugins: unknown id is refused" '! "$tool" plugins off acme.nope 2>/dev/null && ! "$tool" plugins off io.github.gsus67.omarchy-tool 2>/dev/null'
check "plugins: a full bar has no switch and is refused" '[[ $(pl " | .plugins[] | select(.id == \"acme.bar\") | .toggleable") == false ]] && ! "$tool" plugins on acme.bar 2>/dev/null && ! grep -q acme.bar "$work/plugin-calls.log" 2>/dev/null'
"$tool" plugins off acme.weather
check "plugins: off disables it" '[[ $(tail -n1 "$work/plugin-calls.log") == "disable acme.weather" ]] && [[ $(pl ".plugins[] | select(.id == \"acme.weather\") | .enabled") == false ]]'
check "plugins: remembers the bar place" '[[ $(jq -c ".modules.plugins.placements[\"acme.weather\"]" "$OMARCHY_TOOL_CONFIG_DIR/config.json") == "{\"section\":\"right\",\"index\":1}" ]]'
"$tool" plugins on acme.weather
check "plugins: on puts it back in its place" '[[ $(tail -n1 "$work/plugin-calls.log") == "enable acme.weather --section right --index 1" ]]'
"$tool" plugins on acme.dock
check "plugins: on without a saved place uses the default" '[[ $(tail -n1 "$work/plugin-calls.log") == "enable acme.dock" ]]'

check "unknown module fails" '! "$tool" nope status 2>/dev/null'
check "unknown action fails" '! "$tool" windows-disks nope 2>/dev/null'

check "protected system helpers" 'bash "$repo/tests/system-helpers.sh"'
check "standalone Windows VM" 'bash "$repo/tests/windows-vm.sh"'
check "stable Windows shares" 'bash "$repo/tests/windows-shares.sh"'

# Plain Arch with Hyprland, without Omarchy.
# shellcheck source=tests/platform.sh
source "$repo/tests/platform.sh"

# The system package: its staged tree and its packaging files.
# shellcheck source=tests/package.sh
source "$repo/tests/package.sh"

check "localization" 'env -i PATH="$PATH" HOME="$HOME" OMARCHY_TOOL_TEST_PARENT="$work" bash "$repo/tests/i18n.sh"'

# The Omarchy plugin folder: what Omarchy's own checks expect of it.
# shellcheck source=tests/plugin.sh
source "$repo/tests/plugin.sh"

# shellcheck source=tests/session.sh
source "$repo/tests/session.sh"

check "no test reached a system command without a fixture" 'test_guard_verify'
echo
if ((failures)); then
  echo "$failures test(s) failed"
  exit 1
fi
echo "all tests passed"
