# shellcheck shell=bash
# Sourced by run.sh: Proton's user-session lifecycle, no real package/session IO.
# Test expressions expand through check's eval with the harness variables.
# shellcheck disable=SC2016,SC2034,SC2154
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  printf '%s\n' 'Run this test with bash tests/run.sh.' >&2
  exit 1
fi

ep() { "$tool" status | jq -r ".modules[\"exe-proton\"]$1"; }
proton_state="$OMARCHY_TOOL_STATE_DIR/exe-proton"
proton_entry="$OMARCHY_TOOL_APPLICATIONS_DIR/omarchy-tool-run-exe.desktop"
export XDG_CONFIG_HOME="$work/xdg-config"
export UMU_FOLDERS_PATH="$XDG_DATA_HOME"
export OMARCHY_TOOL_TEST_UMU="$work/umu-present"
export OMARCHY_TOOL_TEST_MULTILIB="$work/multilib-enabled"
export OMARCHY_TOOL_TEST_SYSTEMD_LOG="$work/systemd.log"
export OMARCHY_TOOL_TEST_SYSTEMCTL_LOG="$work/systemctl.log"
export OMARCHY_TOOL_TEST_UMU_LOG="$work/umu.log"
export OMARCHY_TOOL_TEST_NOTIFY_LOG="$work/proton-notify.log"
export OMARCHY_TOOL_TEST_MIME_LOG="$work/mime.log"
export OMARCHY_TOOL_TEST_UNIT="$work/preparation-unit"
export OMARCHY_TOOL_TEST_PRIV_LOG="$work/proton-priv.log"
mkdir -p "$XDG_CONFIG_HOME"
# pacman-conf uses the parsed enabled repository list (including Include files).
cat >"$work/quiet-bin/pacman-conf" <<'FAKE'
#!/bin/bash
[[ $* == --repo-list ]] || exit 1
printf 'core\nextra\n'
[[ ! -f $OMARCHY_TOOL_TEST_MULTILIB ]] || echo multilib
FAKE
cp "$work/quiet-bin/pacman" "$work/icons-pacman"
cat >"$work/quiet-bin/pacman" <<'FAKE'
#!/bin/bash
case "$*" in
  '-Q umu-launcher')
    if [[ -f $OMARCHY_TOOL_TEST_UMU ]]; then exit 0; fi
    printf "error: package 'umu-launcher' was not found\n" >&2
    exit 1 ;;
  '-S --needed --noconfirm umu-launcher')
    [[ ${OMARCHY_TOOL_TEST_PACMAN_FAIL:-} != install ]] || exit 1
    echo "$*" >>"$OMARCHY_TOOL_TEST_PACMAN_LOG"
    touch "$OMARCHY_TOOL_TEST_UMU" ;;
  '-R --noconfirm umu-launcher')
    [[ ${OMARCHY_TOOL_TEST_PACMAN_FAIL:-} != remove ]] || exit 1
    echo "$*" >>"$OMARCHY_TOOL_TEST_PACMAN_LOG"
    rm -f "$OMARCHY_TOOL_TEST_UMU" ;;
  *) exit 1 ;;
esac
FAKE
cat >"$work/quiet-bin/xdg-mime" <<'FAKE'
#!/usr/bin/python3
import configparser
import os
from pathlib import Path
import sys
path = Path(os.environ['XDG_CONFIG_HOME']) / 'mimeapps.list'
c = configparser.ConfigParser(interpolation=None)
c.read(path)
a = sys.argv[1:]
if a[:2] == ['query', 'default']:
    print(c.get('Default Applications', a[2], fallback='').rstrip(';'))
elif a[0] == 'default':
    with open(os.environ['OMARCHY_TOOL_TEST_MIME_LOG'], 'a') as log:
        log.write(' '.join(a) + '\n')
    if os.environ.get('OMARCHY_TOOL_TEST_MIME_FAIL') == a[2]:
        sys.exit(1)
    if not c.has_section('Default Applications'):
        c.add_section('Default Applications')
    c.set('Default Applications', a[2], a[1] + ';')
    with path.open('w') as f:
        c.write(f, space_around_delimiters=False)
else:
    sys.exit(1)
FAKE
cat >"$work/quiet-bin/systemd-run" <<'FAKE'
#!/bin/bash
printf '%s\n' "$@" >>"$OMARCHY_TOOL_TEST_SYSTEMD_LOG"
[[ ${OMARCHY_TOOL_TEST_SYSTEMD_FAIL:-} != true ]] || exit 1
# Log without executing: prove enabling never waits for wineboot/downloads.
touch "$OMARCHY_TOOL_TEST_UNIT"
FAKE
cat >"$work/quiet-bin/systemctl" <<'FAKE'
#!/bin/bash
printf '%s\n' "$*" >>"$OMARCHY_TOOL_TEST_SYSTEMCTL_LOG"
case "$*" in
  '--user show --property=Version --value')
    [[ ${OMARCHY_TOOL_TEST_USER_SYSTEMD_FAIL:-} != true ]] || exit 1
    echo 259 ;;
  '--user show omarchy-tool-exe-proton-prepare.service --property=LoadState --value')
    if [[ -f $OMARCHY_TOOL_TEST_UNIT ]]; then echo loaded; else echo not-found; exit 1; fi ;;
  '--user stop omarchy-tool-exe-proton-prepare.service')
    [[ ${OMARCHY_TOOL_TEST_STOP_FAIL:-} != true ]] || exit 1
    rm -f "$OMARCHY_TOOL_TEST_UNIT" ;;
  *) exit 1 ;;
esac
FAKE
cat >"$work/quiet-bin/notify-send" <<'FAKE'
#!/bin/bash
printf '%s\n' "$*" >>"$OMARCHY_TOOL_TEST_NOTIFY_LOG"
FAKE
cat >"$work/quiet-bin/umu-run" <<'FAKE'
#!/bin/bash
printf '%s\n' "$WINEPREFIX|$GAMEID|$PROTONPATH|$PWD|$*" >>"$OMARCHY_TOOL_TEST_UMU_LOG"
[[ -z ${OMARCHY_TOOL_TEST_RUN_OUT:-} ]] || { echo "$OMARCHY_TOOL_TEST_RUN_OUT"; echo "$OMARCHY_TOOL_TEST_RUN_OUT-err" >&2; }
[[ -z ${OMARCHY_TOOL_TEST_UMASK_LOG:-} ]] || umask >"$OMARCHY_TOOL_TEST_UMASK_LOG"
if [[ $* == 'wineboot -u' ]]; then
  mkdir -p "$UMU_FOLDERS_PATH/Steam/compatibilitytools.d/GE-Proton-test" "$WINEPREFIX/drive_c"
  touch "$WINEPREFIX/drive_c/saves"
  [[ ${OMARCHY_TOOL_TEST_WINEBOOT_FAIL:-} != true ]] || exit 1
fi
exit "${OMARCHY_TOOL_TEST_RUN_RC:-0}"
FAKE
chmod +x "$work/quiet-bin/"{pacman,pacman-conf,xdg-mime,systemd-run,systemctl,notify-send,umu-run}
cat >"$XDG_CONFIG_HOME/mimeapps.list" <<'MIME'
# preserve this comment
[Default Applications]
application/x-ms-dos-executable=old-exe.desktop;
application/x-msi=old-msi.desktop;
text/plain=editor.desktop;
[Added Associations]
text/plain=editor.desktop;
MIME
cp "$XDG_CONFIG_HOME/mimeapps.list" "$work/mime-original"
check "exe-proton registered and starts disabled/applied" '"$tool" modules | grep -x exe-proton >/dev/null && [[ $(ep .enabled) == false && $(ep .applied) == true ]]'
check "exe-proton refuses missing multilib before requesting privilege or changing state" \
  '! "$tool" exe-proton enable 2>"$work/proton-error" && grep -q "multilib no está habilitado" "$work/proton-error" && [[ $(ep .enabled) == false && $(ep .applied) == true && ! -e $OMARCHY_TOOL_TEST_PRIV_LOG && ! -e $OMARCHY_TOOL_TEST_UMU && ! -e $proton_entry && ! -e $proton_state ]]'
touch "$OMARCHY_TOOL_TEST_MULTILIB"
check "exe-proton requires a systemd user session to prepare GE-Proton" \
  '! LC_ALL=C.UTF-8 OMARCHY_TOOL_TEST_USER_SYSTEMD_FAIL=true "$tool" exe-proton enable 2>"$work/proton-error" && grep -qF "Start a systemd user session" "$work/proton-error" && [[ $(ep .enabled) == false && ! -e $OMARCHY_TOOL_TEST_PRIV_LOG && ! -e $proton_state ]]'
mkdir -p "$work/proton-fail-bin"
cat >"$work/proton-fail-bin/install" <<'FAKE'
#!/bin/bash
printf '%s\n' "$@" >>"$OMARCHY_TOOL_TEST_INSTALL_LOG"
[[ $4 != */"$OMARCHY_TOOL_TEST_INSTALL_FAIL" ]] || exit 1
exec /usr/bin/install "$@"
FAKE
chmod +x "$work/proton-fail-bin/install"
export OMARCHY_TOOL_TEST_INSTALL_LOG="$work/proton-install.log"
for install_failure in privileged.sh localize.sh; do
  : >"$OMARCHY_TOOL_TEST_INSTALL_LOG"
  check "exe-proton stops at a failed $install_failure uninstaller copy" \
    '! PATH="$work/proton-fail-bin:$PATH" OMARCHY_TOOL_TEST_INSTALL_FAIL="$install_failure" "$tool" exe-proton enable 2>/dev/null && [[ $(ep .enabled) == false && ! -e $proton_state && ! -e $OMARCHY_TOOL_TEST_PRIV_LOG ]] && ! grep -Eq "/(messages.json|run-exe.sh)$" "$OMARCHY_TOOL_TEST_INSTALL_LOG"'
done
unset OMARCHY_TOOL_TEST_INSTALL_LOG
check "exe-proton cancelled privilege leaves the module disabled and keeps defaults untouched" '! OMARCHY_TOOL_PRIV=false "$tool" exe-proton enable 2>/dev/null && [[ $(ep .enabled) == false ]] && cmp -s "$XDG_CONFIG_HOME/mimeapps.list" "$work/mime-original"'
check "exe-proton failed package install leaves the module disabled without claiming the package" '! OMARCHY_TOOL_TEST_PACMAN_FAIL=install "$tool" exe-proton enable 2>/dev/null && [[ $(ep .enabled) == false && ! -f $proton_state/umu-installed && ! -e $proton_entry ]]'
priv_before=$(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG")
"$tool" exe-proton enable
check "exe-proton installs missing umu in exactly one privileged call" '[[ $(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG") == $((priv_before + 1)) && -f $proton_state/umu-installed ]] && grep -qx -- "-S --needed --noconfirm umu-launcher" "$OMARCHY_TOOL_TEST_PACMAN_LOG"'
check "exe-proton installs the versioned runner as an executable user copy" 'cmp -s "$repo/bin/run-exe.sh" "$proton_state/run-exe" && [[ $(stat -c %a "$proton_state/run-exe") == 755 && $(stat -c %u "$proton_state/run-exe") == "$EUID" ]]'
check "exe-proton desktop quotes a state path with spaces and all five MIME types" 'grep -qxF "Exec=/usr/bin/bash \"$proton_state/run-exe\" %f" "$proton_entry" && grep -qxF "NoDisplay=true" "$proton_entry" && grep -qxF "MimeType=application/x-ms-dos-executable;application/vnd.microsoft.portable-executable;application/x-msdownload;application/x-msi;application/x-ms-installer;" "$proton_entry"'
check "exe-proton enables all MIME defaults and saves distinct/empty predecessors" '[[ $(xdg-mime query default application/x-msi) == omarchy-tool-run-exe.desktop && $(jq -r ".[\"application/x-msi\"]" "$proton_state/defaults.json") == old-msi.desktop && $(jq -r ".[\"application/x-msdownload\"]" "$proton_state/defaults.json") == "" && $(ep .applied) == true ]]'
check "exe-proton schedules detached preparation without executing umu in panel" 'grep -qxF -- --user "$OMARCHY_TOOL_TEST_SYSTEMD_LOG" && grep -qxF -- --no-block "$OMARCHY_TOOL_TEST_SYSTEMD_LOG" && grep -qxF -- --collect "$OMARCHY_TOOL_TEST_SYSTEMD_LOG" && grep -qxF -- --unit=omarchy-tool-exe-proton-prepare "$OMARCHY_TOOL_TEST_SYSTEMD_LOG" && grep -qxF "$proton_state/prepare.sh" "$OMARCHY_TOOL_TEST_SYSTEMD_LOG" && grep -qxF "$HOME/.local/share/umu/default" "$OMARCHY_TOOL_TEST_SYSTEMD_LOG" && [[ ! -e $OMARCHY_TOOL_TEST_UMU_LOG ]]'
cp "$proton_state/defaults.json" "$work/defaults-original"
cp "$OMARCHY_TOOL_TEST_SYSTEMD_LOG" "$work/systemd-original"
rm -f -- "$OMARCHY_TOOL_TEST_UMU" "$OMARCHY_TOOL_TEST_MULTILIB"
check "exe-proton failed reapply preserves the enabled choice and installed handler" \
  '! "$tool" exe-proton apply 2>"$work/proton-error" && grep -q "multilib no está habilitado" "$work/proton-error" && [[ $(ep .enabled) == true && -f $proton_entry ]] && cmp -s "$proton_state/defaults.json" "$work/defaults-original"'
touch "$OMARCHY_TOOL_TEST_UMU" "$OMARCHY_TOOL_TEST_MULTILIB"
check "exe-proton repeated apply keeps original defaults and schedules only once" 'OMARCHY_TOOL_PRIV=false "$tool" exe-proton apply && cmp -s "$proton_state/defaults.json" "$work/defaults-original" && cmp -s "$OMARCHY_TOOL_TEST_SYSTEMD_LOG" "$work/systemd-original"'
printf '%s\n' '#!/bin/bash' 'exit 99' >"$proton_state/run-exe"
check "exe-proton apply refreshes an older installed runner without privilege" \
  'OMARCHY_TOOL_PRIV=false "$tool" exe-proton apply && cmp -s "$repo/bin/run-exe.sh" "$proton_state/run-exe" && [[ -x $proton_state/run-exe && $(ep .enabled) == true && $(xdg-mime query default application/x-msi) == omarchy-tool-run-exe.desktop ]] && cmp -s "$proton_state/defaults.json" "$work/defaults-original" && cmp -s "$OMARCHY_TOOL_TEST_SYSTEMD_LOG" "$work/systemd-original"'
rm -f "$proton_entry"
check "exe-proton reapply repairs missing desktop without privilege" 'OMARCHY_TOOL_PRIV=false "$tool" exe-proton apply && [[ -f $proton_entry ]]'
# Run just the queued worker under the fakes to verify its actual command/env.
bash "$proton_state/prepare.sh" "$HOME/.local/share/umu/default"
check "exe-proton preparation uses umu GE-Proton wineboot and notifies readiness" 'grep -qF "umu-default|GE-Proton|" "$OMARCHY_TOOL_TEST_UMU_LOG" && grep -qF "wineboot -u" "$OMARCHY_TOOL_TEST_UMU_LOG" && grep -q "Preparando GE-Proton…" "$OMARCHY_TOOL_TEST_NOTIFY_LOG" && grep -q "Listo: ya puedes abrir .exe con doble clic" "$OMARCHY_TOOL_TEST_NOTIFY_LOG" && grep -qxF "$UMU_FOLDERS_PATH/Steam/compatibilitytools.d/GE-Proton-test" "$proton_state/downloaded"'
# Runner preserves arguments (including spaces), .MSI handling and failures.
touch "$work/program name.EXE" "$work/setup name.MSI"
mkdir -p -- "$XDG_CACHE_HOME"
printf 'old log\n' >"$XDG_CACHE_HOME/run-exe.log"
"$proton_state/run-exe" "$work/program name.EXE"
check "exe-proton runner replaces the legacy regular log with a link" \
  '[[ -L $XDG_CACHE_HOME/run-exe.log && -f $XDG_CACHE_HOME/run-exe.log ]]'
"$proton_state/run-exe" "$work/setup name.MSI"
check "exe-proton runner dispatches EXE and MSI in their containing directory" 'grep -qF "|$work|$work/program name.EXE" "$OMARCHY_TOOL_TEST_UMU_LOG" && grep -qF "|$work|msiexec /i $work/setup name.MSI" "$OMARCHY_TOOL_TEST_UMU_LOG"'
check "exe-proton runner reports failure, preserves exit code and cache log" 'OMARCHY_TOOL_TEST_RUN_RC=23 "$proton_state/run-exe" "$work/program name.EXE"; [[ $? == 23 ]] && grep -qF "Falló: program name.EXE" "$OMARCHY_TOOL_TEST_NOTIFY_LOG" && grep -qF "Código 23. Log: $(readlink -f "$XDG_CACHE_HOME/run-exe.log")" "$OMARCHY_TOOL_TEST_NOTIFY_LOG" && [[ -f $XDG_CACHE_HOME/run-exe.log ]]'
# One private log per launch, latest one behind the legacy run-exe.log link.
run_logs="$XDG_CACHE_HOME/run-exe"
newest_log() { LC_ALL=C find "$run_logs" -maxdepth 1 -type f -name '*.log' -print | LC_ALL=C sort | tail -n 1; }
check "exe-proton runner keeps one private log per launch" '[[ $(stat -c %a "$run_logs") == 700 ]] && [[ $(find "$run_logs" -name "*.log" -perm 600 | wc -l) == 3 && $(find "$run_logs" -type f | wc -l) == 3 ]]'
check "exe-proton runner names logs by time, safe exe name, pid and unique suffix" 'f=$(basename -- "$(newest_log)") && [[ $f =~ ^[0-9]{8}-[0-9]{6}\.[0-9]{9}-program_name\.EXE-[0-9]+-[A-Za-z0-9]{8}\.log$ ]]'
check "exe-proton runner links run-exe.log to the newest log" '[[ -L $XDG_CACHE_HOME/run-exe.log && $(readlink -f "$XDG_CACHE_HOME/run-exe.log") == "$(newest_log)" ]]'
check "exe-proton runner log has header, output, exit code and duration" 'OMARCHY_TOOL_TEST_RUN_OUT="game says hi" OMARCHY_TOOL_TEST_RUN_RC=5 "$proton_state/run-exe" "$work/program name.EXE"; [[ $? == 5 ]] && l=$XDG_CACHE_HOME/run-exe.log && grep -qE "^date: [0-9]{4}-" "$l" && grep -qxF "exe: $(printf %q "$work/program name.EXE")" "$l" && grep -qxF "command: umu-run $(printf %q "$work/program name.EXE")" "$l" && grep -qxF "game says hi" "$l" && grep -qxF "game says hi-err" "$l" && grep -qxF "exit code: 5" "$l" && grep -qE "^duration: [0-9]+s$" "$l"'
check "exe-proton runner logs the msiexec command for MSI" '"$proton_state/run-exe" "$work/setup name.MSI" && grep -qxF "command: umu-run msiexec /i $(printf %q "$work/setup name.MSI")" "$XDG_CACHE_HOME/run-exe.log" && grep -qxF "exit code: 0" "$XDG_CACHE_HOME/run-exe.log"'
weird="$work/"'$(touch pwned) <b>ñ;&|`x'"$(printf 'y%.0s' {1..100}).exe"
touch "$weird"
check "exe-proton runner keeps third-party exe names inert in logs and notifications" '
  "$proton_state/run-exe" "$weird" &&
  f=$(basename -- "$(newest_log)") && slug=${f#*-*-} && slug=${slug%-*-*.log} &&
  [[ $slug =~ ^[A-Za-z0-9._-]+$ && ${#slug} == 64 && ! -e $work/pwned ]] &&
  grep -qF "&lt;b&gt;ñ;&amp;|" "$OMARCHY_TOOL_TEST_NOTIFY_LOG"
'
backslash_name='x\074b\076y.exe'
backslash_body='x\\074b\\076y.exe'
touch "$work/$backslash_name"
check "exe-proton runner preserves literal backslashes in notification bodies" '
  "$proton_state/run-exe" "$work/$backslash_name" &&
  grep -qF -- "$backslash_body" "$OMARCHY_TOOL_TEST_NOTIFY_LOG"
'
check "exe-proton runner uses the home cache when XDG_CACHE_HOME is relative" '
  XDG_CACHE_HOME=relative-cache OMARCHY_TOOL_TEST_RUN_OUT=relative-cache-fallback \
    "$proton_state/run-exe" "$work/program name.EXE" &&
  [[ ! -e $work/relative-cache && -L $HOME/.cache/run-exe.log ]] &&
  grep -qxF -- relative-cache-fallback "$HOME/.cache/run-exe.log"
'
check "exe-proton runner keeps the caller umask for the game" '(umask 022; OMARCHY_TOOL_TEST_UMASK_LOG="$work/game-umask" "$proton_state/run-exe" "$work/program name.EXE") && [[ $(cat "$work/game-umask") == 0022 ]]'
rotation_cache="$work/rotation-cache"
mkdir -p -- "$rotation_cache/run-exe"
log_marker='Omarchy Tool Proton log'
for i in {01..35}; do
  # Future dates exercise rotation when the newest launch sorts first.
  printf '%s\n' "$log_marker" >"$rotation_cache/run-exe/20990101-0000$i.000000000-game.exe-$i-AbCd1234.log"
done
foreign_log="$rotation_cache/run-exe/20000101-000000.000000000-other.exe-1-AbCd1234.log"
printf 'unrelated\n' >"$foreign_log"
foreign_link="$rotation_cache/run-exe/20000101-000000.000000000-other.exe-2-AbCd1234.log"
foreign_short="$rotation_cache/run-exe/20200101-000001-foreign.log"
ln -s -- "$foreign_log" "$foreign_link"
touch "$foreign_short"
check "exe-proton rotates only its own logs and retains the current one despite clock changes" '
  XDG_CACHE_HOME="$rotation_cache" "$proton_state/run-exe" "$work/program name.EXE" &&
  [[ -f $rotation_cache/run-exe.log && $(<"$foreign_log") == unrelated && -L $foreign_link && -f $foreign_short ]] &&
  [[ ! -e $rotation_cache/run-exe/20990101-000006.000000000-game.exe-06-AbCd1234.log &&
     -f $rotation_cache/run-exe/20990101-000007.000000000-game.exe-07-AbCd1234.log ]] &&
  [[ $(find "$rotation_cache/run-exe" -maxdepth 1 -type f | wc -l) == 32 ]]
'
active_log="$rotation_cache/run-exe/20000101-000000.000000000-active.exe-3-AbCd1234.log"
printf '%s\n' "$log_marker" >"$active_log"
check "exe-proton rotation preserves logs still held open by another launch" '
  (flock -x 7 && XDG_CACHE_HOME="$rotation_cache" "$proton_state/run-exe" "$work/program name.EXE" && [[ -f $active_log ]]) 7<"$active_log" &&
  XDG_CACHE_HOME="$rotation_cache" "$proton_state/run-exe" "$work/program name.EXE" && [[ ! -e $active_log ]]
'
mkdir -p -- "$work/symlink-cache"
mkdir -m 755 -- "$work/log-link-target"
ln -s -- "$work/log-link-target" "$work/symlink-cache/run-exe"
check "exe-proton runner does not write or chmod through a symlinked log directory" \
  'XDG_CACHE_HOME="$work/symlink-cache" OMARCHY_TOOL_TEST_RUN_RC=18 "$proton_state/run-exe" "$work/program name.EXE"; [[ $? == 18 && $(stat -c %a "$work/log-link-target") == 755 && -z $(ls -A "$work/log-link-target") && ! -e $work/symlink-cache/run-exe.log ]]'
mkdir -p -- "$work/latest-cache/run-exe" "$work/latest-link-target"
ln -s -- "$work/latest-link-target" "$work/latest-cache/run-exe.log"
check "exe-proton replaces a directory symlink at run-exe.log without changing its target" \
  'XDG_CACHE_HOME="$work/latest-cache" "$proton_state/run-exe" "$work/program name.EXE" && [[ -f $work/latest-cache/run-exe.log && -L $work/latest-cache/run-exe.log && -z $(ls -A "$work/latest-link-target") ]]'
mkdir -p -- "$work/latest-directory/run-exe.log"
check "exe-proton leaves an unrelated directory at run-exe.log alone" \
  'XDG_CACHE_HOME="$work/latest-directory" "$proton_state/run-exe" "$work/program name.EXE" && [[ -z $(ls -A "$work/latest-directory/run-exe.log") ]]'
mkdir -p -- "$work/readonly-cache"
chmod 500 -- "$work/readonly-cache"
check "exe-proton launches when the cache directory is read-only" \
  'XDG_CACHE_HOME="$work/readonly-cache" OMARCHY_TOOL_TEST_RUN_RC=17 "$proton_state/run-exe" "$work/program name.EXE"; [[ $? == 17 && ! -e $work/readonly-cache/run-exe ]]'
chmod 700 -- "$work/readonly-cache"
touch "$work/cache-is-a-file"
check "exe-proton runner still launches when the log cannot be written" 'XDG_CACHE_HOME="$work/cache-is-a-file" OMARCHY_TOOL_TEST_RUN_RC=7 "$proton_state/run-exe" "$work/program name.EXE"; [[ $? == 7 ]] && grep -qF "Código 7. Log: /dev/null" "$OMARCHY_TOOL_TEST_NOTIFY_LOG"'
check "exe-proton cancellation retains ownership and defaults for retry" '! OMARCHY_TOOL_PRIV=false "$tool" exe-proton disable 2>/dev/null && [[ -f $proton_state/umu-installed && -f $proton_entry && $(xdg-mime query default application/x-msi) == omarchy-tool-run-exe.desktop ]]'
"$tool" exe-proton apply
check "exe-proton disable stops prep, removes owned package/download and keeps saves" '[[ ! -d $proton_state && ! -e $proton_entry && ! -e $OMARCHY_TOOL_TEST_UMU && ! -e $UMU_FOLDERS_PATH/Steam/compatibilitytools.d/GE-Proton-test && -f $HOME/.local/share/umu/default/drive_c/saves ]] && grep -qxF -- "--user stop omarchy-tool-exe-proton-prepare.service" "$OMARCHY_TOOL_TEST_SYSTEMCTL_LOG"'
check "exe-proton restores per-MIME defaults, unsets empty ones, preserves others" '[[ $(xdg-mime query default application/x-ms-dos-executable) == old-exe.desktop && $(xdg-mime query default application/x-msi) == old-msi.desktop && -z $(xdg-mime query default application/x-msdownload) && $(xdg-mime query default text/plain) == editor.desktop ]] && ! grep -q omarchy-tool-run-exe "$XDG_CONFIG_HOME/mimeapps.list"'
check "exe-proton disable is idempotent without privilege" 'OMARCHY_TOOL_PRIV=false "$tool" exe-proton disable && [[ $(ep .applied) == true ]]'
# Existing installs are never claimed, including umu's other compatibility dir.
touch "$OMARCHY_TOOL_TEST_UMU"
mkdir -p "$UMU_FOLDERS_PATH/umu/compatibilitytools/GE-Proton-existing"
cp "$OMARCHY_TOOL_TEST_SYSTEMD_LOG" "$work/systemd-original"
rm -f -- "$OMARCHY_TOOL_TEST_MULTILIB"
check "exe-proton uses existing umu and GE-Proton without multilib or systemd preparation" 'OMARCHY_TOOL_TEST_USER_SYSTEMD_FAIL=true OMARCHY_TOOL_PRIV=false "$tool" exe-proton enable && [[ ! -e $proton_state/umu-installed && ! -e $proton_state/downloaded && ! -e $proton_state/queued ]] && cmp -s "$OMARCHY_TOOL_TEST_SYSTEMD_LOG" "$work/systemd-original"'
touch "$OMARCHY_TOOL_TEST_MULTILIB"
"$tool" exe-proton disable
check "exe-proton does not remove a pre-existing package or GE-Proton" '[[ -f $OMARCHY_TOOL_TEST_UMU && -d $UMU_FOLDERS_PATH/umu/compatibilitytools/GE-Proton-existing ]]'
check "exe-proton partial MIME failure leaves the module disabled and retains the original snapshot" '! OMARCHY_TOOL_TEST_MIME_FAIL=application/x-msdownload "$tool" exe-proton enable 2>/dev/null && [[ $(ep .enabled) == false && $(jq -r ".[\"application/x-msi\"]" "$proton_state/defaults.json") == old-msi.desktop ]]'
check "exe-proton apply leaves partial MIME associations alone" '"$tool" exe-proton apply && [[ -f $proton_entry && $(xdg-mime query default application/x-ms-dos-executable) == omarchy-tool-run-exe.desktop ]]'
check "exe-proton can explicitly disable partial setup and retain cleanup on error" \
  '! OMARCHY_TOOL_TEST_MIME_FAIL=application/x-msi "$tool" exe-proton disable 2>/dev/null && [[ -f $proton_state/defaults.json ]]'
check "exe-proton apply retries explicit cleanup and restores all MIME defaults" \
  '"$tool" exe-proton apply && [[ $(xdg-mime query default application/x-ms-dos-executable) == old-exe.desktop && $(xdg-mime query default application/x-msi) == old-msi.desktop && -z $(xdg-mime query default application/x-msdownload) && ! -d $proton_state ]]'
# Exact legacy reference, embedded so the .ref files can be removed.
mkdir -p "$HOME/.local/bin" "$XDG_DATA_HOME/applications"
cat >"$HOME/.local/bin/run-exe" <<'LEGACY'
#!/bin/bash
# Ejecuta un .exe/.msi con Proton (GE-Proton) vía umu-launcher
export WINEPREFIX="${WINEPREFIX:-$HOME/.local/share/umu/default}"
export GAMEID="${GAMEID:-umu-default}"
export PROTONPATH="${PROTONPATH:-GE-Proton}"
f="$1"; [ -n "$f" ] || exit 1
log="$HOME/.cache/run-exe.log"
mkdir -p "$(dirname "$log")"
cd "$(dirname "$f")" || exit 1
name=$(basename "$f")
notify-send -i wine "Ejecutando con Proton" "$name" 2>/dev/null
case "${f,,}" in
  *.msi) umu-run msiexec /i "$f" >"$log" 2>&1 ;;
  *)     umu-run "$f" >"$log" 2>&1 ;;
esac
rc=$?
[ $rc -ne 0 ] && notify-send -u critical -i dialog-error "Falló: $name" "Código $rc. Log: $log" 2>/dev/null
exit $rc
LEGACY
cp "$HOME/.local/bin/run-exe" "$work/run-exe-original"
printf '[Desktop Entry]\nType=Application\nExec=%s/.local/bin/run-exe %%f\n' "$HOME" >"$XDG_DATA_HOME/applications/run-exe.desktop"
check "exe-proton recognizes exact manual script and home-specific Exec" '"$tool" exe-proton adoptable'
printf '# edited\n' >>"$HOME/.local/bin/run-exe"
check "exe-proton refuses edited legacy script" '! "$tool" exe-proton adoptable'
"$tool" exe-proton enable
check "exe-proton keeps modified manual files" '[[ -f $HOME/.local/bin/run-exe && -f $XDG_DATA_HOME/applications/run-exe.desktop ]]'
"$tool" exe-proton disable
cp "$work/run-exe-original" "$HOME/.local/bin/run-exe"
sed -i 's|^Exec=.*|Exec=/opt/other %f|' "$XDG_DATA_HOME/applications/run-exe.desktop"
check "exe-proton refuses legacy desktop pointing elsewhere" '! "$tool" exe-proton adoptable'
printf '[Desktop Entry]\nExec=%s/.local/bin/run-exe %%f\n' "$HOME" >"$XDG_DATA_HOME/applications/run-exe.desktop"
xdg-mime default run-exe.desktop application/x-msi
"$tool" exe-proton enable
check "exe-proton adopts manual files and takes over MIME with only one handler" '[[ ! -e $HOME/.local/bin/run-exe && ! -e $XDG_DATA_HOME/applications/run-exe.desktop && -f $proton_entry && $(xdg-mime query default application/x-msi) == omarchy-tool-run-exe.desktop ]]'
"$tool" exe-proton disable
check "exe-proton does not restore the deleted manual handler" '[[ -z $(xdg-mime query default application/x-msi) && $(xdg-mime query default application/x-ms-dos-executable) == old-exe.desktop ]]'
# Failed scheduling/preparation/removal is recoverable without losing ownership.
rm -rf "$UMU_FOLDERS_PATH/umu/compatibilitytools/GE-Proton-existing"
rm -f "$OMARCHY_TOOL_TEST_UMU"
check "exe-proton failed background scheduling leaves the module disabled and is retryable" '! OMARCHY_TOOL_TEST_SYSTEMD_FAIL=true "$tool" exe-proton enable 2>/dev/null && [[ $(ep .enabled) == false && ! -e $proton_state/queued && -f $proton_state/umu-installed ]]'
cp -a -- "$proton_state" "$work/proton-failed-state"
cp -- "$OMARCHY_TOOL_TEST_PRIV_LOG" "$work/proton-priv-before-apply"
cp -- "$XDG_CONFIG_HOME/mimeapps.list" "$work/proton-mime-before-apply"
check "apply preserves failed Proton setup and makes no privileged request" \
  '"$tool" apply && [[ $(ep .enabled) == false && -f $proton_entry && -f $OMARCHY_TOOL_TEST_UMU ]] && cmp -s "$OMARCHY_TOOL_TEST_PRIV_LOG" "$work/proton-priv-before-apply" && cmp -s "$XDG_CONFIG_HOME/mimeapps.list" "$work/proton-mime-before-apply" && diff -qr -- "$work/proton-failed-state" "$proton_state"'
check "retrying Proton setup after apply reuses the owned package" \
  '"$tool" exe-proton enable && [[ $(ep .enabled) == true && -f $proton_state/umu-installed ]] && cmp -s "$OMARCHY_TOOL_TEST_PRIV_LOG" "$work/proton-priv-before-apply"'
check "exe-proton failed wineboot still records its download and notifies failure" '! OMARCHY_TOOL_TEST_WINEBOOT_FAIL=true bash "$proton_state/prepare.sh" "$HOME/.local/share/umu/default" && [[ -s $proton_state/downloaded ]] && grep -q "No se pudo preparar GE-Proton" "$OMARCHY_TOOL_TEST_NOTIFY_LOG"'
check "exe-proton failed stop keeps state, entry and package" '! OMARCHY_TOOL_TEST_STOP_FAIL=true "$tool" exe-proton disable 2>/dev/null && [[ -f $proton_state/umu-installed && -f $proton_entry && -f $OMARCHY_TOOL_TEST_UMU ]]'
check "exe-proton failed package removal keeps ownership for retry" '! OMARCHY_TOOL_TEST_PACMAN_FAIL=remove "$tool" exe-proton apply 2>/dev/null && [[ -f $proton_state/umu-installed ]]'
"$tool" exe-proton apply
check "exe-proton apply retries removal and keeps prefix after failed preparation" '[[ ! -d $proton_state && -f $HOME/.local/share/umu/default/drive_c/saves && ! -e $UMU_FOLDERS_PATH/Steam/compatibilitytools.d/GE-Proton-test ]]'
check "exe-proton partial setup retains its owned package for uninstall" \
  '! OMARCHY_TOOL_TEST_MIME_FAIL=application/x-msi "$tool" exe-proton enable 2>/dev/null && [[ $(ep .enabled) == false && -f $proton_entry && -f $proton_state/umu-installed ]]'
# The copy must work after the repository disappears: no TOOL_DIR dependency.
check "exe-proton copied uninstall cancellation retains ownership" '! OMARCHY_TOOL_PRIV=false bash "$OMARCHY_TOOL_STATE_DIR/uninstall.sh" "$work/missing-plugin" && [[ -d $proton_state && -f $proton_state/umu-installed ]]'
priv_before=$(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG")
bash "$OMARCHY_TOOL_STATE_DIR/uninstall.sh" "$work/missing-plugin"
if [[ $(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG") == "$((priv_before + 1))" &&
      $(tail -n1 "$OMARCHY_TOOL_TEST_PRIV_LOG") == "/usr/bin/bash $OMARCHY_TOOL_SYSTEM_DIR/root.sh uninstall --owned-umu" ]]; then
  pass "exe-proton uninstall uses one protected request"
else
  bad "exe-proton uninstall uses one protected request"
fi
check "exe-proton copied uninstaller restores MIME and removes state but never saves" '[[ ! -d $OMARCHY_TOOL_STATE_DIR && ! -e $proton_entry && ! -e $OMARCHY_TOOL_TEST_UMU && -f $HOME/.local/share/umu/default/drive_c/saves && $(xdg-mime query default application/x-ms-dos-executable) == old-exe.desktop && -z $(xdg-mime query default application/x-msi) ]]'
check "exe-proton uninstall is idempotent without privilege" 'OMARCHY_TOOL_PRIV=false bash "$repo/bin/uninstall.sh" "$work/missing-plugin"'

# --- Proton save copies: same throwaway home, default prefix and folder.
export OMARCHY_TOOL_WINESERVER_PID=""
saves_user="$HOME/.local/share/umu/default/drive_c/users/steamuser"
saves_dir="$HOME/Documents/Partidas Proton"
mkdir -p "$saves_user/Saved Games/Mi Juego"
printf 'partida' >"$saves_user/Saved Games/Mi Juego/slot.sav"
check "saves listing works while the Proton module is off" '"$tool" exe-proton saves-list >"$work/saves-list.json" && jq -e ".prefixExists and .groups == [{name:\"Mi Juego\",area:\"Saved Games\",bytes:7}] and .copies == []" "$work/saves-list.json" >/dev/null'
: >"$work/notify-all.log"
check "save asks for no password and sends one completion notification" 'priv_before=$(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG") && OMARCHY_TOOL_PRIV=false "$tool" exe-proton saves-save && [[ $(wc -l <"$OMARCHY_TOOL_TEST_PRIV_LOG") == "$priv_before" && $(wc -l <"$work/notify-all.log") == 1 ]] && grep -qF "Partidas y datos guardados." "$work/notify-all.log"'
saves_name=$(find "$saves_dir" -name 'partidas-*' -printf '%f\n')
check "preview lists what a copy contains" '[[ $("$tool" exe-proton saves-preview "$saves_name" | jq -r ".groups[0].name") == "Mi Juego" ]]'
check "open Proton refuses save with the reason and a notification" '! OMARCHY_TOOL_WINESERVER_PID=4242 "$tool" exe-proton saves-save 2>"$work/saves-error" && grep -qF "cierra Proton antes de guardar o cargar" "$work/saves-error" && grep -qF "cierra Proton antes de guardar o cargar" "$work/notify-all.log"'
printf 'nueva' >"$saves_user/Saved Games/Mi Juego/slot.sav"
: >"$work/notify-all.log"
check "load restores the copy and says a previous copy was kept" '"$tool" exe-proton saves-load "$saves_name" && [[ $(<"$saves_user/Saved Games/Mi Juego/slot.sav") == partida ]] && [[ -n $(find "$saves_dir" -name "antes-de-cargar-*") ]] && grep -qF "Partidas y datos cargados. Se conservó una copia previa." "$work/notify-all.log"'
check "bad copy name fails with a reason and changes nothing" '! "$tool" exe-proton saves-load "../x" 2>"$work/saves-error" && grep -qF "nombre de copia no válido" "$work/saves-error"'
check "status keeps its lightweight Proton shape" '"$tool" status | jq -e ".modules[\"exe-proton\"] | keys == [\"applied\",\"available\",\"enabled\",\"summary\"]" >/dev/null'
check "explicit WINEPREFIX selects another prefix" 'mkdir -p "$work/other-prefix/drive_c/users/steamuser/Documents/Otro" && printf x >"$work/other-prefix/drive_c/users/steamuser/Documents/Otro/a" && [[ $(WINEPREFIX="$work/other-prefix" "$tool" exe-proton saves-list | jq -r ".groups[0].name") == Otro ]]'

# While a change holds the lock: reads go on, changes wait.
mkfifo "$work/release-lock"
flock "$XDG_RUNTIME_DIR/omarchy-tool.lock" bash -c 'touch "$1"; read -r _ <"$2"' _ "$work/lock-held" "$work/release-lock" &
lock_holder=$!
until [[ -e $work/lock-held ]]; do sleep 0.05; done
check "listing does not wait for the lock" 'timeout 5 "$tool" exe-proton saves-list >/dev/null'
check "preview does not wait for the lock" 'timeout 5 "$tool" exe-proton saves-preview "$saves_name" >/dev/null'
check "saving waits for the lock" 'timeout 0.5 "$tool" exe-proton saves-save; [[ $? == 124 ]]'
check "loading waits for the lock" 'timeout 0.5 "$tool" exe-proton saves-load "$saves_name"; [[ $? == 124 ]]'
printf '\n' >"$work/release-lock"
wait "$lock_holder"

# The automatic copy: once at startup, nothing left running, nothing while off.
check "apply makes no automatic copy while off" '"$tool" apply && [[ -z $(find "$saves_dir" -name "automatica-*") ]]'
check "the switch stays off without a chosen folder and says why" '! "$tool" proton-saves enable 2>"$work/saves-error" && grep -qF "Primero elige la carpeta" "$work/saves-error" && [[ $("$tool" status | jq -r ".modules[\"proton-saves\"].enabled") == false ]] && [[ $("$tool" exe-proton saves-list | jq -r .auto) == false ]]'
check "the listing says no folder was chosen yet" '[[ $("$tool" exe-proton saves-list | jq -r .folderChosen) == false ]]'
"$tool" exe-proton saves-folder "$HOME/Documents"
check "the listing says a folder was chosen" '[[ $("$tool" exe-proton saves-list | jq -r .folderChosen) == true ]]'
: >"$work/notify-all.log"
check "the switch turns on with a chosen folder and says so" '"$tool" proton-saves enable && [[ $("$tool" status | jq -r ".modules[\"proton-saves\"].enabled") == true ]] && grep -qF "Copia automática activada." "$work/notify-all.log"'
check "apply copies once when on, then skips unchanged data" '"$tool" apply && "$tool" apply && [[ $(find "$saves_dir" -name "automatica-*" | wc -l) == 1 ]]'
printf 'cambio' >"$saves_user/Saved Games/Mi Juego/slot.sav"
check "enabling and disabling never make the startup copy" '"$tool" exe-proton enable && "$tool" exe-proton disable && [[ $(find "$saves_dir" -name "automatica-*" | wc -l) == 1 ]]'
check "folder action refuses missing paths and the prefix" '! "$tool" exe-proton saves-folder "$work/missing" 2>/dev/null && ! "$tool" exe-proton saves-folder "$saves_user" 2>/dev/null'
mkdir -p "$work/disk with space"
check "folder action stores the chosen folder" '"$tool" exe-proton saves-folder "$work/disk with space" && [[ $("$tool" exe-proton saves-list | jq -r .folder) == "$work/disk with space" && -d "$work/disk with space/Partidas Proton" ]]'
rm -rf "$work/disk with space/Partidas Proton"
: >"$work/notify-all.log"
check "unavailable folder notifies without failing apply" '"$tool" apply && grep -qF "no se pudo crear la copia automática" "$work/notify-all.log" && [[ ! -e "$work/disk with space/Partidas Proton" ]]'
check "emptying the folder returns to the default and turns the switch off" '"$tool" exe-proton saves-folder "" && [[ $("$tool" exe-proton saves-list | jq -r .folder) == "$HOME/Documents" && $("$tool" status | jq -r ".modules[\"proton-saves\"].enabled") == false ]]'
"$tool" exe-proton saves-folder "$HOME/Documents"
"$tool" proton-saves enable
: >"$work/notify-all.log"
check "the switch turns off, copies stay" '"$tool" proton-saves disable && [[ $("$tool" exe-proton saves-list | jq -r .auto) == false && -n $(find "$saves_dir" -name "automatica-*") ]] && grep -qF "Copia automática desactivada." "$work/notify-all.log"'

# A config from before the switch: automatic on, but no folder ever chosen.
mv "$OMARCHY_TOOL_CONFIG_DIR/config.json" "$work/config-before-old"
printf '{"modules":{"exe-proton":{"savesAuto":true}}}\n' >"$OMARCHY_TOOL_CONFIG_DIR/config.json"
printf 'otra' >"$saves_user/Saved Games/Mi Juego/slot.sav"
cleanup_automatic=$(find "$saves_dir" -name "automatica-*" | wc -l)
check "an old config without a folder shows the switch off" '[[ $("$tool" status | jq -r ".modules[\"proton-saves\"].enabled") == false ]]'
check "an old config without a folder makes no startup copy" '"$tool" apply && [[ $(find "$saves_dir" -name "automatica-*" | wc -l) == "$cleanup_automatic" ]]'
mv "$work/config-before-old" "$OMARCHY_TOOL_CONFIG_DIR/config.json"
: >"$work/notify-all.log"
check "applying a folder says so" '"$tool" exe-proton saves-folder "$HOME/Documents" && grep -qF "Carpeta de copias guardada." "$work/notify-all.log"'
"$tool" proton-saves enable
: >"$work/notify-all.log"
check "emptying the folder says the switch went off" '"$tool" exe-proton saves-folder "" && grep -qF "Copia automática desactivada." "$work/notify-all.log"'
: >"$work/notify-all.log"
"$tool" exe-proton saves-folder "$HOME/Documents"
"$tool" proton-saves enable
: >"$work/notify-all.log"
check "turning the switch off never talks about removing anything" '"$tool" proton-saves disable && ! grep -qF "retirando" "$work/notify-all.log" && ! grep -qF "Limpieza" "$work/notify-all.log"'
: >"$work/notify-all.log"
check "turning it on doesn't announce preparing anything" '"$tool" proton-saves enable && ! grep -qF "Preparando" "$work/notify-all.log"'
"$tool" proton-saves disable

# Neither switching off nor uninstalling touches a copy.
saves_sum=$(find "$saves_dir" -type f -exec md5sum {} + | sort)
"$tool" exe-proton enable
"$tool" exe-proton disable
check "disabling keeps every copy" '[[ $(find "$saves_dir" -type f -exec md5sum {} + | sort) == "$saves_sum" ]]'
"$tool" apply
bash "$OMARCHY_TOOL_STATE_DIR/uninstall.sh" "$work/missing-plugin"
check "uninstalling keeps every copy" '[[ $(find "$saves_dir" -type f -exec md5sum {} + | sort) == "$saves_sum" ]]'
cp "$work/icons-pacman" "$work/quiet-bin/pacman"
export OMARCHY_TOOL_TEST_PRIV_LOG="$work/default-priv.log"
