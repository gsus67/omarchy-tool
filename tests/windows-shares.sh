#!/bin/bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
base="$work/tree"
trap 'rm -rf -- "$work"' EXIT
# shellcheck source=tests/command-guards.sh
source "$repo/tests/command-guards.sh"
test_guard_init "$work"
trap 'test_guard_cleanup "$?" "$work"' EXIT
umask 022
export HOME="$work/home" XDG_RUNTIME_DIR="$work/runtime" LC_ALL=C.UTF-8
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus" OMARCHY_TOOL_OMARCHY=/usr/bin/false
export XDG_CONFIG_HOME="$work/home/.config" XDG_DATA_HOME="$work/home/.local/share"
export OMARCHY_TOOL_COMPOSE="$work/compose.yml" OMARCHY_TOOL_CONFIG_DIR="$work/config"
export OMARCHY_TOOL_SYSTEM_DIR="$work/system" OMARCHY_TOOL_STATE_DIR="$work/state"
export OMARCHY_TOOL_SHARE_BASES="$base/home:$base/mnt" OMARCHY_TOOL_TRUSTED_UID="$EUID"
export OMARCHY_TOOL_WINDOWS_SHARED="$work/Windows" OMARCHY_TOOL_VM_PID="" OMARCHY_TOOL_RDP_OPEN=0
export OMARCHY_TOOL_UDEV_RULES="$work/rules" OMARCHY_TOOL_EXE_BIN_DIR="$work/bin"
export OMARCHY_TOOL_TEST_PRIV_LOG="$work/priv.log" OMARCHY_TOOL_TEST_ORDER="$work/order.log"
export OMARCHY_TOOL_APPLICATIONS_DIR="$work/apps" OMARCHY_TOOL_HYPR_DIR="$work/hypr"
export OMARCHY_TOOL_MENU_FILE="$work/menu" OMARCHY_TOOL_PLUGINS_DIR="$work/plugins"
export OMARCHY_TOOL_PACKAGE_DIR="$work/no-package" OMARCHY_TOOL_SHELL_JSON="$work/shell.json"
export OMARCHY_TOOL_PRIV="$repo/tests/fixtures/fake-system-priv"

export PATH="$work/bin:$PATH"
nested="$base/home/user/Juegos"
interpolated="$base/mnt/\${X-..}"
space="$base/mnt/disco a"
unicode="$base/mnt/d'b{c}&é"
tool="$repo/bin/omarchy-tool"
compose=$OMARCHY_TOOL_COMPOSE
state=$OMARCHY_TOOL_STATE_DIR
config="$OMARCHY_TOOL_CONFIG_DIR/config.json"
mkdir -p -- "$base/mnt" "$nested" "$interpolated" "$space" "$unicode" "$HOME" "$XDG_RUNTIME_DIR" "$state" \
  "$OMARCHY_TOOL_CONFIG_DIR" "$OMARCHY_TOOL_WINDOWS_SHARED" "$work/bin"
cat >"$work/original.yml" <<'YAML'
services:
  windows:
    volumes:
      - /test:/shared
YAML
cat >"$work/bin/findmnt" <<'FAKE'
#!/bin/bash
if [[ $# == 3 && $1 == --noheadings && $2 == --mountpoint ]]; then
  [[ -d $3 && ${3##*/} != unmounted && $3 != "${TEST_OFFLINE_DISK:-}" ]]
else
  exec /usr/bin/findmnt "$@"
fi
FAKE
cat >"$work/bin/notify-send" <<'FAKE'
#!/bin/bash
if [[ $* == *'remove unsafe Windows shares'* ]]; then
  printf 'warning\n' >>"$OMARCHY_TOOL_TEST_ORDER"
fi
FAKE
cp -- "$work/bin/notify-send" "$work/bin/omarchy-notification-send"
cat >"$work/bin/omarchy-windows-vm" <<'FAKE'
#!/bin/bash
[[ $* == 'launch --keep-alive' ]] || exit 77
printf 'launch\n' >>"$OMARCHY_TOOL_TEST_ORDER"
FAKE
printf '%s\n' '#!/bin/bash' 'exit 0' >"$work/bin/omarchy-launch-webapp"
printf '%s\n' '#!/bin/bash' 'exit 77' >"$work/bin/docker"
cp -- "$repo/tests/fixtures/fake-docker-compose" "$work/bin/docker-compose"
chmod +x -- "$work/bin/"*
cp -- "$work/original.yml" "$compose"

writer() { /usr/bin/bash "$repo/bin/compose-edit.sh" "$@"; }
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
offline_disk() (
  "$tool" windows-disks add "$space" Test
  "$tool" windows-disks enable
  cp -- "$compose" "$work/mounted-compose"
  : >"$OMARCHY_TOOL_TEST_ORDER"
  export TEST_OFFLINE_DISK="$space"
  "$tool" windows-disks status | jq -e '.unsafeApplied == false and .disks[0].reason == "unmounted"' >/dev/null
  "$tool" apply
  [[ $(<"$OMARCHY_TOOL_TEST_ORDER") == priv ]]
  cmp -- "$work/original.yml" "$compose"
  "$tool" windows-disks status | jq -e '.disks | length == 1' >/dev/null
  rmdir -- "$space"
  cp -- "$work/mounted-compose" "$compose"
  : >"$OMARCHY_TOOL_TEST_ORDER"
  "$tool" windows-disks status | jq -e '.unsafeApplied == false and .disks[0].reason == "missing"' >/dev/null
  "$tool" apply
  [[ $(<"$OMARCHY_TOOL_TEST_ORDER") == priv ]]
  cmp -- "$work/original.yml" "$compose"
  : >"$OMARCHY_TOOL_TEST_ORDER"
  "$tool" apply
  [[ ! -s $OMARCHY_TOOL_TEST_ORDER ]]
  mkdir -- "$space"
  "$tool" windows-disks disable
  "$tool" windows-disks remove "$space"
  rm -- "$OMARCHY_TOOL_TEST_PRIV_LOG" "$OMARCHY_TOOL_TEST_ORDER"
  echo 'ok: offline disks keep their choice and retire applied binds without an unsafe-path warning'
)
other_home() (
  # shellcheck source=bin/share-paths.sh
  source "$repo/bin/share-paths.sh"
  unset OMARCHY_TOOL_SHARE_BASES
  local_home=$(getent passwd "$EUID" | cut -d: -f6)
  other=/home/omarchy-tool-test-foreign
  [[ $local_home != "$other" && $(share_path_reason "$other") == nested ]]
  echo 'ok: a different account home is refused'
)
foreign_compose() (
  printf 'foreign layout\n' >"$compose"
  chmod 440 -- "$compose"
  cp -- "$compose" "$work/foreign"
  before=$(stat -c '%d:%i:%a:%Y' -- "$compose")
  writer
  cmp -- "$work/foreign" "$compose"
  [[ $(stat -c '%d:%i:%a:%Y' -- "$compose") == "$before" ]]
  chmod 600 -- "$compose"
  cp -- "$work/original.yml" "$compose"
  echo 'ok: cleanup leaves a foreign layout intact'
)
case ${1:-} in
  offline-disk) offline_disk; exit ;;
  other-home) other_home; exit ;;
  foreign-compose) foreign_compose; exit ;;
esac
offline_disk
other_home
foreign_compose
rejects() {
  local label=$1 path=$2 message=$3
  if writer --share "$path" 2>"$work/writer-error"; then
    fail "$label accepted by the compose writer"
  fi
  grep -qiF -- "$message" "$work/writer-error" || fail "$label missing compose diagnostic"
  cmp -s -- "$work/original.yml" "$compose" || fail "$label changed the compose"
  if "$tool" windows-disks add "$path" Test 2>"$work/add-error"; then
    fail "$label accepted by windows-disks add"
  fi
  grep -qiF -- "$message" "$work/add-error" || fail "$label missing CLI diagnostic"
}

rejects x1 "$nested" 'share a mounted disk or your whole home folder'
rejects x2 "$interpolated" 'refusing characters'
echo 'ok: x1–x2. subdirectories and Compose interpolation rejected on both paths'

writer --share "$space" --share "$unicode"
grep -qxF -- "      - \"$space:/shared2\"" "$compose"
grep -qxF -- "      - \"$unicode:/shared3\"" "$compose"
[[ $(docker-compose -f "$compose" up) == "$(printf 'MOUNT %s /shared2\nMOUNT %s /shared3' "$space" "$unicode")" ]]
echo 'ok: x3. supported printable UTF-8 and spaces survive compose unchanged'

cp -- "$work/original.yml" "$compose"
for bad in ':' ',' '"' "\\" '#' '$' $'\t' $'\n' $'\xff'; do
  name="$base/mnt/disc$bad"
  mkdir -- "$name"
  rejects x4 "$name" 'refusing characters'
done
echo 'ok: x4. reserved and non-printable characters are rejected'

OMARCHY_TOOL_TRUSTED_UID="" rejects x5 "$space" 'unsafe owner or permissions'
chmod g+w -- "$base/mnt"
rejects x5 "$space" 'unsafe owner or permissions'
chmod g-w -- "$base/mnt"
mkdir -- "$base/mnt/unmounted"
rejects x5 "$base/mnt/unmounted" 'share a mounted disk or your whole home folder'
rejects x5 "$base/mnt/missing" 'not a folder'
ln -s -- "$base/mnt" "$base/alias"
OMARCHY_TOOL_SHARE_BASES="$base/alias" rejects x5 "$base/alias/disco a" 'symlink'
ln -s -- "$space" "$base/mnt/link"
rejects x5 "$base/mnt/link" 'symlink'
echo 'ok: x5. writable, unmounted and symlink shares are refused'

seed_legacy() {
  cp -- "$work/original.yml" "$compose"
  printf '      - "%s:/shared2"\n' "$nested" >>"$compose"
  printf '%s\n' "$(stat -c %Y "$compose")" "--share $nested" >"$state/compose.applied"
}
seed_legacy
jq -n --arg nested "$nested" --arg safe "$space" '{modules:{"windows-disks":{enabled:true,disks:[
  {name:"Old",path:$nested,letter:"X"}, {name:"Safe",path:$safe,letter:"Y"}]}}}' >"$config"

"$tool" windows-disks status | jq -e '.unsafeApplied and (.disks[0] | .shareable == false and .reason == "nested") and (.disks[1].share | endswith("Data2"))' >/dev/null
touch -d '+2 seconds' -- "$compose"
chmod 000 -- "$compose"
"$tool" windows-disks status | jq -e '.unsafeApplied' >/dev/null
chmod 600 -- "$compose"
disks_txt="$OMARCHY_TOOL_WINDOWS_SHARED/Omarchy Tool/Discos/discos.txt"
"$tool" session >"$work/session.log" 2>&1 &
session_pid=$!
for _ in {1..100}; do
  [[ -s $disks_txt ]] && break
  sleep 0.05
done
kill "$session_pid" 2>/dev/null || :
wait "$session_pid" || :
[[ $(<"$OMARCHY_TOOL_TEST_ORDER") == $'warning\npriv' ]]
[[ $(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG") == 1 ]]
[[ $(docker-compose -f "$compose" config) == "MOUNT $space /shared2" ]]
[[ $(cat -- "$disks_txt") == $'Y|\\\\host.lan\\Data2|Safe\r' ]]
"$tool" windows-disks status | jq -e '.unsafeApplied == false and .disks[0].shareable == false and .disks[1].shareable' >/dev/null
echo 'ok: x6. login warns once, retires the stale bind and renumbers Data2'

# x7: the negative cases above check both entry points. Check that the
# positive table agrees too, including a whole home and UTF-8 punctuation.
for path in "$base/home/user" "$space" "$unicode"; do
  export HOME
  if [[ $path == "$base/home/user" ]]; then HOME=$path; else HOME="$work/home"; fi
  writer --share "$path"
  "$tool" windows-disks remove "$space"
  "$tool" windows-disks add "$path" Test
  [[ $(docker-compose -f "$compose" config) == "MOUNT $path /shared2" ]]
  "$tool" windows-disks remove "$path"
done
echo 'ok: x7. positive and negative tables agree across writer and CLI'

seed_legacy
jq '.modules["usb-windows"].enabled = true' "$config" >"$work/config-new"
mv -- "$work/config-new" "$config"
: >"$OMARCHY_TOOL_TEST_ORDER"
"$tool" usb-windows console-open
[[ $(<"$OMARCHY_TOOL_TEST_ORDER") == $'warning\npriv\nlaunch' ]]
seed_legacy
: >"$OMARCHY_TOOL_TEST_ORDER"
if OMARCHY_TOOL_PRIV=false "$tool" usb-windows console-open 2>/dev/null; then exit 1; fi
[[ $(<"$OMARCHY_TOOL_TEST_ORDER") == warning ]]
echo 'ok: x8. console waits for migration and respects cancellation'

"$tool" uninstall
cmp -s -- "$work/original.yml" "$compose"
[[ ! -e $OMARCHY_TOOL_SYSTEM_DIR && ! -e $state ]]
echo 'ok: x9. uninstall clears legacy shares and removes the protected helpers'

# The standalone compose uses explicit bind sources without Docker's mkdir.
mv -- "$compose" "$work/omarchy-saved"
export OMARCHY_TOOL_VM_DIR="$work/standalone"
mkdir -- "$OMARCHY_TOOL_VM_DIR"
standalone="$OMARCHY_TOOL_VM_DIR/docker-compose.yml"
cp -- "$work/original.yml" "$standalone"
chmod 600 -- "$standalone"
printf '%s\n' "$EUID" >"$OMARCHY_TOOL_VM_DIR/owner"
writer --share "$space"
grep -qFx "        source: \"$space\" # omarchy-tool share" "$standalone"
grep -qFx '        target: /shared2 # omarchy-tool share' "$standalone"
grep -qFx '          create_host_path: false # omarchy-tool share' "$standalone"
if writer --share "$nested" 2>/dev/null; then exit 1; fi
cp -- "$work/omarchy-saved" "$compose"
if writer --share "$space" 2>/dev/null; then exit 1; fi
rm -- "$compose"
writer
cmp -s -- "$work/original.yml" "$standalone"
echo 'ok: x10. standalone binds are safe, removable and refused when both composes exist'
