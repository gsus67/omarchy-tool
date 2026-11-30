#!/bin/bash
# Verify bootstrap, versioning and removal using a non-root privilege runner.
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# shellcheck source=tests/command-guards.sh
source "$repo/tests/command-guards.sh"
test_guard_init "$work"
trap 'test_guard_cleanup "$?" "$work"' EXIT
umask 022

export HOME="$work/home" XDG_RUNTIME_DIR="$work/runtime" LC_ALL=C.UTF-8
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus" OMARCHY_TOOL_OMARCHY=/usr/bin/false
export XDG_CONFIG_HOME="$work/home/.config" XDG_DATA_HOME="$work/home/.local/share" XDG_CACHE_HOME="$work/home/.cache"
export OMARCHY_TOOL_THUMBNAILERS_DIR="$work/thumbnailers" OMARCHY_TOOL_VM_PID=""
export OMARCHY_TOOL_STATE_DIR="$work/state" OMARCHY_TOOL_CONFIG_DIR="$work/config"
export OMARCHY_TOOL_SYSTEM_DIR="$work/system" OMARCHY_TOOL_TRUSTED_UID="$EUID"
export OMARCHY_TOOL_UDEV_RULES="$work/rules" OMARCHY_TOOL_EXE_BIN_DIR="$work/bin"
export OMARCHY_TOOL_COMPOSE="$work/compose.yml" OMARCHY_TOOL_APPLICATIONS_DIR="$work/apps"
export OMARCHY_TOOL_HYPR_DIR="$work/hypr" OMARCHY_TOOL_MENU_FILE="$work/menu"
export OMARCHY_TOOL_PLUGINS_DIR="$work/plugins" OMARCHY_TOOL_PACKAGE_DIR="$work/absent"
export OMARCHY_TOOL_SHELL_JSON="$work/shell.json" OMARCHY_TOOL_WINDOWS_SHARED="$work/Windows"
export OMARCHY_TOOL_TEST_PRIV_LOG="$work/priv.log" OMARCHY_TOOL_TEST_PACKAGE="$work/package/usr/share/omarchy-tool"
export OMARCHY_TOOL_PRIV="$repo/tests/fixtures/fake-system-priv"
export PATH="$work/bin:$PATH"
mkdir -p -- "$HOME" "$XDG_RUNTIME_DIR" "$OMARCHY_TOOL_STATE_DIR" "$work/bin" "$work/plugin"
cp -a -- "$repo"/{bin,i18n,manifest.json} "$work/plugin/"
tool="$work/plugin/bin/omarchy-tool"
log=$OMARCHY_TOOL_TEST_PRIV_LOG
sys=$OMARCHY_TOOL_SYSTEM_DIR
state=$OMARCHY_TOOL_STATE_DIR

missing_bundle() {
  # The runner accepts empty Bash input, so prove it was never invoked.
  mv -- "$work/plugin/bin/usb-live.sh" "$work/missing-helper"
  if "$tool" system-helpers reinstall >"$work/output" 2>&1; then
    echo 'FAIL: a missing bundle reported success' >&2
    exit 1
  fi
  [[ ! -e $log && ! -e $sys ]]
  mv -- "$work/missing-helper" "$work/plugin/bin/usb-live.sh"
  echo 'ok: missing bundle fails before any privilege request'
}
private_lock() (
  flock -x 6
  timeout -k 1 3 "$tool" system-helpers reinstall 6<&-
  [[ $(stat -c %a -- "$work/.omarchy-tool.lock") == 600 ]]
  timeout -k 1 3 bash "$sys/root.sh" uninstall 6<&-
  [[ ! -e $sys ]]
  echo 'ok: bootstrap, dispatch and uninstall ignore locks on the public parent'
) 6<"$work"
lock_validation() {
  local lock_dir=$work/lock-validation lock failed=0
  lock="$lock_dir/.omarchy-tool.lock"
  # shellcheck source=bin/system-trust.sh
  source "$repo/bin/system-trust.sh"
  mkdir -m 700 -- "$lock_dir"
  (umask 077; : >"$lock_dir/target")
  ln -s -- target "$lock"
  if (system_lock "$lock_dir/system"); then
    echo 'FAIL: system_lock accepted a symbolic link' >&2
    failed=1
  else
    echo 'ok: system_lock rejects a symbolic link'
  fi
  rm -- "$lock"
  mv -- "$lock_dir/target" "$lock"
  (system_lock "$lock_dir/system")
  chmod 0644 -- "$lock"
  if (system_lock "$lock_dir/system"); then
    echo 'FAIL: system_lock accepted mode 0644' >&2
    failed=1
  else
    echo 'ok: system_lock rejects mode 0644'
  fi
  return "$failed"
}
case ${1:-} in
  missing-bundle) missing_bundle; exit ;;
  private-lock) private_lock; exit ;;
  lock-validation) lock_validation; exit ;;
esac
missing_bundle
private_lock
lock_validation
rm -- "$log" "$log.stdin"

# a: a single feed on first use, then an ordinary protected argv.
"$tool" web-devices add 1b1c:2b0d Test
"$tool" web-devices enable
[[ $(<"$log") == '/usr/bin/bash -s -- install webhid 1b1c:2b0d' ]]
[[ -s $log.stdin && -f $OMARCHY_TOOL_UDEV_RULES && $(stat -c %a "$sys") == 755 ]]
# shellcheck source=bin/root/files.sh
source "$repo/bin/root/files.sh"
for file in "${system_sources[@]}"; do
  cmp -- "$work/plugin/$file" "$sys/${file##*/}"
  [[ $(stat -c %a "$sys/${file##*/}") == 644 ]]
done
(cd -- "$sys" && tail -n +2 SOURCE | sha256sum --check --strict --status)
"$tool" web-devices disable
[[ $(wc -l <"$log") == 2 && $(tail -n1 "$log") == "/usr/bin/bash $sys/root.sh webhid" ]]
echo 'ok: a. bootstrap and dispatch use one request each'

# b: obsolete state scripts must never cross the privilege boundary.
export TEST_SENTINEL="$work/sentinel"
cat >"$state/compose-edit.sh" <<'FAKE'
#!/bin/bash
: >"$TEST_SENTINEL"
FAKE
cp -- "$state/compose-edit.sh" "$state/i18n.sh"
cp -- "$state/compose-edit.sh" "$state/compose-shares.sh"
cp -- "$state/compose-edit.sh" "$state/usb-live.sh"
printf 'services:\n  windows:\n    volumes:\n      - /test:/shared\n' >"$OMARCHY_TOOL_COMPOSE"
printf '%s\n' "$(stat -c %Y "$OMARCHY_TOOL_COMPOSE")" '--share /home/test/old' >"$state/compose.applied"
"$tool" windows-disks disable
"$tool" apply
[[ ! -e $state/compose-edit.sh && ! -e $state/compose-shares.sh && ! -e $state/usb-live.sh ]]
[[ ! -e $TEST_SENTINEL ]]
if grep -qF -- "$state/" "$log" "$log.stdin"; then exit 1; fi
echo 'ok: b. user-state scripts stay outside the privilege boundary'

# c: a same-version change needs an explicit reinstall. A version change
# bootstraps automatically, and a truncated stream leaves SYS intact.
printf '\n# changed\n' >>"$work/plugin/bin/udev-webhid.sh"
before=$(wc -l <"$log")
if "$tool" web-devices enable 2>"$work/error"; then exit 1; fi
grep -qF 'system-helpers reinstall' "$work/error"
[[ $(wc -l <"$log") == "$before" ]]
"$tool" system-helpers reinstall
[[ $(tail -n1 "$log") == '/usr/bin/bash -s -- install reinstall' ]]
"$tool" web-devices enable
printf '\n# changed again\n' >>"$work/plugin/bin/udev-webhid.sh"
jq '.version = "10.2.3"' "$work/plugin/manifest.json" >"$work/manifest"
mv -- "$work/manifest" "$work/plugin/manifest.json"
mv -- "$work/plugin/bin/usb-live.sh" "$work/missing-helper"
before=$(wc -l <"$log")
if "$tool" web-devices disable 2>"$work/error"; then exit 1; fi
[[ $(wc -l <"$log") == "$before" && $(head -n1 "$sys/SOURCE") != 10.2.3 ]]
mv -- "$work/missing-helper" "$work/plugin/bin/usb-live.sh"
"$tool" web-devices disable
[[ $(tail -n1 "$log") == '/usr/bin/bash -s -- install webhid' && $(head -n1 "$sys/SOURCE") == 10.2.3 ]]
cmp -- "$work/plugin/bin/udev-webhid.sh" "$sys/udev-webhid.sh"
cp -- "$sys/SOURCE" "$work/source-before"
# bash accepts function bodies as they arrive, but a partial declaration
# must never publish a partial tree.
if head -c 4096 "$log.stdin" | /usr/bin/bash -s -- install webhid 2>/dev/null; then exit 1; fi
cmp -- "$work/source-before" "$sys/SOURCE"
echo 'ok: c. explicit same-version reinstall, version bump and truncated input'

# d: installing an absent package replaces the link as the user.
cat >"$work/bin/pacman" <<'FAKE'
#!/bin/bash
case "$*" in
  '-Q icoutils'|'-Q umu-launcher')
    if [[ -f $TEST_PACKAGE ]]; then exit 0; fi
    printf "error: package '%s' was not found\n" "$2" >&2
    exit 1
    ;;
  '-S --needed --noconfirm icoutils') : >"$TEST_PACKAGE" ;;
  '-R --noconfirm icoutils'|'-R --noconfirm umu-launcher')
    case ${TEST_REMOVE_RESULT:-} in
      required)
        printf "error: failed to prepare transaction (could not satisfy dependencies)\n:: removing %s breaks dependency '%s' required by example\n" "$3" "$3" >&2
        exit 1
        ;;
      fatal) printf 'error: failed to init transaction (unable to lock database)\n' >&2; exit 1 ;;
    esac
    rm -f -- "$TEST_PACKAGE"
    ;;
  *) exit 77 ;;
esac
FAKE
chmod +x -- "$work/bin/pacman"
export TEST_PACKAGE="$work/icoutils"
required_packages() {
  local helper
  for helper in exe-icons exe-proton; do
    touch -- "$TEST_PACKAGE"
    TEST_REMOVE_RESULT=required bash "$sys/$helper.sh" remove --owned 2>"$work/error"
    [[ -f $TEST_PACKAGE ]]
    grep -qF 'another package depends on it' "$work/error"
    if TEST_REMOVE_RESULT=fatal bash "$sys/$helper.sh" remove --owned 2>"$work/error"; then exit 1; fi
    grep -qF 'unable to lock database' "$work/error"
  done
  rm -- "$TEST_PACKAGE"
  echo 'ok: packages with dependents are kept and unrelated pacman errors fail'
}
ln -s -- "$work/target" "$state/exe-icons.icoutils-installed"
"$tool" exe-icons enable
[[ ! -e $work/target && -f $state/exe-icons.icoutils-installed && ! -L $state/exe-icons.icoutils-installed ]]
"$tool" exe-icons disable
required_packages
echo 'ok: d. ownership markers replace links without following them'

# e: refuse the dispatcher when an ancestor or a helper is writable,
# or a helper is a symbolic link.
chmod g+w -- "$sys"
if /usr/bin/bash "$sys/root.sh" reinstall 2>/dev/null; then exit 1; fi
chmod g-w -- "$sys"
chmod o+w -- "$sys/udev-webhid.sh"
if /usr/bin/bash "$sys/root.sh" reinstall 2>/dev/null; then exit 1; fi
chmod o-w -- "$sys/udev-webhid.sh"
mv -- "$sys/udev-webhid.sh" "$work/udev"
ln -s -- "$work/udev" "$sys/udev-webhid.sh"
if /usr/bin/bash "$sys/root.sh" reinstall 2>/dev/null; then exit 1; fi
mv -fT -- "$work/udev" "$sys/udev-webhid.sh"
echo 'ok: e. writable system paths and symlinked helpers are refused'

# f: a package is only trusted when the whole staged path is protected.
bash "$repo/packaging/stage.sh" "$work/package" "$repo"
package="$OMARCHY_TOOL_TEST_PACKAGE/bin/omarchy-tool"
chmod g+w -- "$work/package/usr"
before=$(wc -l <"$log")
if "$package" web-devices enable 2>"$work/error"; then exit 1; fi
grep -qF 'unsafe owner or permissions' "$work/error"
[[ $(wc -l <"$log") == "$before" ]]
chmod g-w -- "$work/package/usr"
(
  flock -x 6
  timeout -k 1 3 "$package" web-devices enable 6<&-
) 6<"$work"
[[ $(tail -n1 "$log") == "/usr/bin/bash $OMARCHY_TOOL_TEST_PACKAGE/bin/root/root.sh webhid 1b1c:2b0d" ]]
cmp -- "$repo/bin/udev-webhid.sh" "$sys/udev-webhid.sh"
echo 'ok: f. stage bootstrap uses the trusted package launcher'

# g: after package/plugin removal the cached uninstaller needs only SYS.
"$tool" install
mv -- "$work/plugin" "$work/removed-plugin"
mv -- "$work/package" "$work/removed-package"
if OMARCHY_TOOL_PRIV=false bash "$state/uninstall.sh" "$work/plugin"; then exit 1; fi
[[ -f $state/uninstall.sh && -f $OMARCHY_TOOL_UDEV_RULES && -d $sys ]]
# An invalid layout containing an owned line still blocks cleanup.
printf 'invalid\n      - /test:/shared2\n' >"$OMARCHY_TOOL_COMPOSE"
if bash "$state/uninstall.sh" "$work/plugin" 2>"$work/error"; then exit 1; fi
[[ -f $OMARCHY_TOOL_UDEV_RULES && -f $state/uninstall.sh && -d $sys ]]
# A foreign layout can stay read-only and byte-for-byte intact.
printf 'invalid\n' >"$OMARCHY_TOOL_COMPOSE"
chmod 440 -- "$OMARCHY_TOOL_COMPOSE"
cp -- "$OMARCHY_TOOL_COMPOSE" "$work/foreign-compose"
mkdir -p -- "$state/exe-proton"
touch -- "$state/exe-icons.icoutils-installed" "$state/exe-proton/umu-installed" "$TEST_PACKAGE"
cat >"$state/exe-proton/cleanup.sh" <<'FAKE'
#!/bin/bash
[[ ! -e ${BASH_SOURCE[0]%/*}/umu-installed ]]
FAKE
before=$(wc -l <"$log")
TEST_REMOVE_RESULT=required bash "$state/uninstall.sh" "$work/plugin" 2>"$work/error"
[[ -f $TEST_PACKAGE ]]
grep -qF 'Keeping icoutils because another package depends on it.' "$work/error"
grep -qF 'Keeping umu-launcher because another package depends on it.' "$work/error"
cmp -- "$OMARCHY_TOOL_COMPOSE" "$work/foreign-compose"
[[ $(stat -c %a -- "$OMARCHY_TOOL_COMPOSE") == 440 ]]
[[ $(wc -l <"$log") == "$((before + 1))" && $(tail -n1 "$log") == "/usr/bin/bash $sys/root.sh uninstall --owned-icoutils --owned-umu" ]]
[[ ! -e $state && ! -e $OMARCHY_TOOL_CONFIG_DIR && ! -e $sys && ! -e $OMARCHY_TOOL_UDEV_RULES ]]
# Older cached state without SYS is retained without prompting.
mkdir -- "$state"
touch -- "$state/compose.applied"
before=$(wc -l <"$log")
if bash "$repo/bin/uninstall.sh" "$work/plugin" 2>"$work/error"; then exit 1; fi
grep -qF 'system-helpers reinstall' "$work/error"
[[ -f $state/compose.applied && $(wc -l <"$log") == "$before" ]]
echo 'ok: g. uninstall stops on failure, can retry, and uses only SYS'

# Root-mode checks need a user namespace. They only inspect paths, and never
# run a system action or invoke an elevated command on the host.
if unshare --user --map-root-user true 2>/dev/null; then
  # shellcheck disable=SC2016 # Values are evaluated inside the user namespace.
  unshare --user --map-root-user bash -ec '
    source "$1/bin/system-trust.sh"
    source "$1/bin/share-paths.sh"
    export OMARCHY_TOOL_SHARE_BASES="$2" OMARCHY_TOOL_TRUSTED_UID="$(stat -c %u /usr/bin/bash)"
    [[ $EUID == 0 && $(system_directory) == /usr/local/lib/omarchy-tool &&
      $(share_path_reason "$2/folder") == nested ]]
    [[ $(PKEXEC_UID="$3" HOME=/home/omarchy-tool-test-foreign share_path_reason /home/omarchy-tool-test-foreign) == nested ]]
    if system_trusted /usr/bin/bash; then exit 1; fi
    if bash "$1/bin/root/root.sh" reinstall; then exit 1; fi
  ' _ "$repo" "$work" "$EUID"
else
  echo 'skip: EUID=0 isolation requires an available user namespace'
fi
