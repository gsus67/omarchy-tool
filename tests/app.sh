# Application launcher and desktop integration. Sourced by tests/run.sh so it
# shares the throwaway HOME, applications directory and shell configuration.
# Variables come from tests/run.sh, and check expressions expand through eval.
# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154,SC2016

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  printf '%s\n' 'Run this test with bash tests/run.sh.' >&2
  exit 1
fi

fake_quickshell="$work/quiet-bin/quickshell"
# Logs every call; `ipc` answers with the exit code in qs-ipc-status (1, no
# instance running, unless a test says otherwise).
cat >"$fake_quickshell" <<FAKE
#!/bin/bash
printf '%s\n' "\$*" >>"$work/quickshell-args"
if [[ \$1 == ipc ]]; then exit "\$(cat "$work/qs-ipc-status" 2>/dev/null || echo 1)"; fi
FAKE
chmod +x "$fake_quickshell"

# An upgrade can still have the old bar-widget placement. Installing the app
# must retain the plugin as a non-widget service and remove that stale slot.
jq '.bar.layout.right += [{"id":"io.github.gsus67.omarchy-tool","inline":true,"settings":{"keep":0,"migrate":2}}]' \
  "$OMARCHY_TOOL_SHELL_JSON" >"$OMARCHY_TOOL_SHELL_JSON.tmp"
mv "$OMARCHY_TOOL_SHELL_JSON.tmp" "$OMARCHY_TOOL_SHELL_JSON"
shell_target="$work/shell-target.json"
mv -- "$OMARCHY_TOOL_SHELL_JSON" "$shell_target"
ln -s -- "$(basename -- "$shell_target")" "$OMARCHY_TOOL_SHELL_JSON"
chmod 0640 -- "$shell_target"
# The user's own settings on the entry Omarchy made, and another plugin.
jq '.plugins = [{"id":"io.github.gsus67.omarchy-tool","enabled":true,"settings":{"keep":1}},{"id":"other.plugin"}]' \
  "$shell_target" >"$work/shell-target.new" && cat -- "$work/shell-target.new" >"$shell_target"
rm -f -- "$work/shell-target.new"
cp -- "$shell_target" "$work/shell-before.json"

"$tool" install
check "app install creates its launcher entry" '[[ -f $app_entry && $(stat -c %a "$app_entry") == 644 ]]'
check "app desktop entry launches the repository app without a terminal" \
  'grep -qxF "Exec=\"$repo/bin/gfa-tool-app\"" "$app_entry" && grep -qxF "Type=Application" "$app_entry" && grep -qxF "Terminal=false" "$app_entry"'
check "a checkout install leaves Omarchy's shell configuration alone" \
  'cmp -s -- "$shell_target" "$work/shell-before.json"'

# Only the copy Omarchy loads as a plugin migrates shell.json.
plugin_xdg="$work/plugin-xdg"
plugin_dir="$plugin_xdg/omarchy/plugins/io.github.gsus67.omarchy-tool"
mkdir -p -- "$plugin_dir"
(cd -- "$repo" && git ls-files -z --cached --others --exclude-standard | xargs -0 cp --parents -a -t "$plugin_dir" --)
plugin_tool="$plugin_dir/bin/gfa-tool"
plugin_run() { XDG_CONFIG_HOME="$plugin_xdg" "$plugin_tool" "$@"; }
plugin_run install
check "plugin install migrates the old widget to a service entry" \
  '[[ $(jq "[.bar.layout[][]? | select(.id == \"io.github.gsus67.omarchy-tool\")] | length" "$OMARCHY_TOOL_SHELL_JSON") == 0 && $(jq "[.plugins[]? | select(.id == \"io.github.gsus67.omarchy-tool\")] | length" "$OMARCHY_TOOL_SHELL_JSON") == 1 ]]'
check "plugin install keeps the existing service entry and its place" \
  'jq -e ".plugins == [{\"id\":\"io.github.gsus67.omarchy-tool\",\"inline\":true,\"enabled\":true,\"settings\":{\"keep\":1,\"migrate\":2}},{\"id\":\"other.plugin\"}]" "$OMARCHY_TOOL_SHELL_JSON" >/dev/null'
check "plugin install preserves the shell configuration link and permissions" \
  '[[ -L $OMARCHY_TOOL_SHELL_JSON && $(stat -c %a "$shell_target") == 640 ]]'
check "plugin install leaves no shell configuration temporary" \
  '! compgen -G "$work/.omarchy-tool-shell.*" >/dev/null'
shell_inode=$(stat -c %i -- "$shell_target")
plugin_run install
check "plugin install does not rewrite a shell configuration that needs no change" \
  '[[ $(stat -c %i -- "$shell_target") == "$shell_inode" ]]'
jq '.plugins = [{"id":"other.plugin"}] | .bar.layout.left += [{"id":"io.github.gsus67.omarchy-tool","inline":true}]' \
  "$shell_target" >"$work/shell-target.new" && cat -- "$work/shell-target.new" >"$shell_target"
rm -f -- "$work/shell-target.new"
plugin_run install
check "plugin install adds a missing service entry after the others, with the bar settings" \
  'jq -e ".plugins == [{\"id\":\"other.plugin\"},{\"id\":\"io.github.gsus67.omarchy-tool\",\"inline\":true}]" "$OMARCHY_TOOL_SHELL_JSON" >/dev/null && [[ $(stat -c %i -- "$shell_target") != "$shell_inode" ]]'
# The lock is independent of XDG_RUNTIME_DIR and follows the destination.
shell_lock=$(dirname -- "$shell_target")
jq '.plugins = []' "$shell_target" >"$work/shell-target.new" && cat -- "$work/shell-target.new" >"$shell_target"
rm -f -- "$work/shell-target.new"
flock "$shell_lock" sleep 2 &
lock_holder=$!
for _ in {1..50}; do flock -n "$shell_lock" true 2>/dev/null || break; sleep 0.05; done
lock_start=$(date +%s%N)
plugin_run install
lock_waited=$((($(date +%s%N) - lock_start) / 1000000))
wait "$lock_holder" 2>/dev/null || :
check "plugin install waits for the shell configuration directory lock" \
  '((lock_waited >= 1000)) && jq -e ".plugins == [{\"id\":\"io.github.gsus67.omarchy-tool\"}]" "$OMARCHY_TOOL_SHELL_JSON" >/dev/null'

# Simulate Omarchy saving without our directory lock, after jq has run.
mkdir -p "$work/shell-race/bin"
shell_race_target="$work/shell-race/real.json"
shell_race_link="$work/shell-race/shell.json"
printf '{}\n' >"$shell_race_target"
chmod 0440 "$shell_race_target"
ln -s real.json "$shell_race_link"
cat >"$work/shell-race/bin/chmod" <<'FAKE'
#!/bin/bash
/usr/bin/chmod "$@" || exit
if [[ $1 == "--reference=$shell_race_target" &&
  ( ${shell_race_repeat:-0} == 1 || ! -e $shell_race_target.saved ) ]]; then
  printf '{"external":true}\n' >"$shell_race_target.next"
  /usr/bin/chmod 0440 "$shell_race_target.next"
  mv -fT -- "$shell_race_target.next" "$shell_race_target"
  printf 'saved\n' >>"$shell_race_target.saved"
fi
FAKE
chmod 700 "$work/shell-race/bin/chmod"
check "shell update retries after an external save and preserves the link and mode" \
  'PATH="$work/shell-race/bin:$PATH" shell_race_target="$shell_race_target" bash -c '\''source "$1"; shell_json_update "$2" install ".ours = true"'\'' _ "$repo/bin/shell-integration.sh" "$shell_race_link" &&
   jq -e ". == {external:true,ours:true}" "$shell_race_link" >/dev/null &&
   [[ -L $shell_race_link && $(stat -c %a "$shell_race_target") == 440 ]]'
check "shell update gives up on repeated external saves" \
  'PATH="$work/shell-race/bin:$PATH" shell_race_target="$shell_race_target" shell_race_repeat=1 timeout 5 bash -c '\''source "$1"; shell_json_update "$2" install ".ours = false"'\'' _ "$repo/bin/shell-integration.sh" "$shell_race_link";
   [[ $? == 1 && $(wc -l <"$shell_race_target.saved") == 4 ]] &&
   jq -e ". == {external:true}" "$shell_race_link" >/dev/null'

cp -- "$OMARCHY_TOOL_SHELL_JSON" "$work/shell-valid.json"
printf '{\n' >"$OMARCHY_TOOL_SHELL_JSON"
plugin_run install >/dev/null 2>&1 || :
check "failed shell migration leaves no temporary file" \
  '! compgen -G "$work/.omarchy-tool-shell.*" >/dev/null'
cp -- "$work/shell-valid.json" "$OMARCHY_TOOL_SHELL_JSON"

shell_empty_target="$work/shell-empty-target.json"
shell_empty_link="$work/shell-empty.json"
: >"$shell_empty_target"
chmod 0640 -- "$shell_empty_target"
ln -s shell-empty-target.json "$shell_empty_link"
check "plugin install reports an empty shell configuration and preserves its link and mode" \
  '! OMARCHY_TOOL_SHELL_JSON="$shell_empty_link" plugin_run install >"$work/shell-empty.log" 2>&1 &&
   grep -qF "jq no produjo un documento JSON" "$work/shell-empty.log" &&
   ! LC_ALL=C OMARCHY_TOOL_SHELL_JSON="$shell_empty_link" plugin_run install >"$work/shell-empty.log" 2>&1 &&
   grep -qF "jq did not produce a JSON document" "$work/shell-empty.log" &&
   [[ $(readlink -- "$shell_empty_link") == shell-empty-target.json && -f $shell_empty_target &&
      ! -s $shell_empty_target && $(stat -c %a "$shell_empty_target") == 640 ]] &&
   ! compgen -G "$work/.omarchy-tool-shell.*" >/dev/null'
shell_empty_inode=$(stat -c %i -- "$shell_empty_target")
check "uninstall finishes with an empty shell configuration without replacing it" \
  '(export OMARCHY_TOOL_SHELL_JSON="$shell_empty_link" OMARCHY_TOOL_STATE_DIR="$work/empty-state"
    export OMARCHY_TOOL_CONFIG_DIR="$work/empty-config" OMARCHY_TOOL_APPLICATIONS_DIR="$work/empty-applications"
    export OMARCHY_TOOL_MENU_FILE="$work/empty-menu" OMARCHY_TOOL_HYPR_DIR="$work/empty-hypr"
    mkdir -p -- "$OMARCHY_TOOL_STATE_DIR" "$OMARCHY_TOOL_CONFIG_DIR" "$OMARCHY_TOOL_APPLICATIONS_DIR" &&
    cp -- "$app_entry" "$OMARCHY_TOOL_APPLICATIONS_DIR/gfa-tool.desktop" &&
    sed "s|/bin/gfa-tool-app|/bin/omarchy-tool-app|" -- "$app_entry" >"$OMARCHY_TOOL_APPLICATIONS_DIR/omarchy-tool.desktop" &&
    bash "$repo/bin/uninstall.sh" "$work/missing-plugin" &&
    [[ ! -e $OMARCHY_TOOL_STATE_DIR && ! -e $OMARCHY_TOOL_CONFIG_DIR &&
       ! -e $OMARCHY_TOOL_APPLICATIONS_DIR/gfa-tool.desktop &&
       ! -e $OMARCHY_TOOL_APPLICATIONS_DIR/omarchy-tool.desktop &&
       $(readlink -- "$shell_empty_link") == shell-empty-target.json &&
       $(stat -c "%i:%a:%s" -- "$shell_empty_target") == "$shell_empty_inode:640:0" ]] &&
    ! compgen -G "$work/.omarchy-tool-shell.*" >/dev/null)'
printf "%s\n" '{"plugins":[{"id":"other.plugin"}],"external":true}' >"$shell_empty_target"
check "plugin install succeeds after the shell configuration is restored" \
  'OMARCHY_TOOL_SHELL_JSON="$shell_empty_link" plugin_run install &&
   jq -e ". == {plugins:[{id:\"other.plugin\"},{id:\"io.github.gsus67.omarchy-tool\"}],external:true}" "$shell_empty_link" >/dev/null &&
   [[ $(readlink -- "$shell_empty_link") == shell-empty-target.json && $(stat -c %a "$shell_empty_target") == 640 ]]'

# The checkout's entry again, for the launcher checks below.
"$tool" install

qs_args="$work/quickshell-args"
rm -f -- "$qs_args"
OMARCHY_TOOL_QUICKSHELL="$fake_quickshell" "$repo/bin/gfa-tool-app"
check "app launcher starts its private configuration when none runs" \
  '[[ $(head -n 1 "$qs_args") == "ipc -p $repo call gfa-tool open" && $(tail -n 1 "$qs_args") == "-n -p $repo" ]]'
echo 0 >"$work/qs-ipc-status"
rm -f -- "$qs_args"
OMARCHY_TOOL_QUICKSHELL="$fake_quickshell" "$repo/bin/gfa-tool-app" open
check "app launcher only opens an instance that already runs" \
  '[[ $(<"$qs_args") == "ipc -p $repo call gfa-tool open" ]]'
rm -f -- "$qs_args"
OMARCHY_TOOL_QUICKSHELL="$fake_quickshell" "$repo/bin/gfa-tool-app" toggle
check "app launcher forwards toggle to an instance that already runs" \
  '[[ $(<"$qs_args") == "ipc -p $repo call gfa-tool toggle" ]]'
echo 1 >"$work/qs-ipc-status"
rm -f -- "$qs_args"
OMARCHY_TOOL_QUICKSHELL="$fake_quickshell" "$repo/bin/gfa-tool-app" toggle
check "app launcher toggle starts the app when none runs" \
  '[[ $(tail -n 1 "$qs_args") == "-n -p $repo" ]]'
check "app launcher refuses an unknown command" \
  'OMARCHY_TOOL_QUICKSHELL="$fake_quickshell" "$repo/bin/gfa-tool-app" bogus 2>/dev/null; [[ $? == 2 ]]'
echo 0 >"$work/qs-ipc-status"
rm -f -- "$qs_args"
OMARCHY_TOOL_QUICKSHELL="$fake_quickshell" "$repo/bin/omarchy-tool-app" open
check "the old omarchy-tool-app name still opens the app (alias until v0.1.0)" \
  '[[ $(<"$qs_args") == "ipc -p $repo call gfa-tool open" ]]'
echo 1 >"$work/qs-ipc-status"
check "the window title and IPC target are GFA Tool" \
  'grep -qF "property string ipcTarget: \"gfa-tool\"" "$repo/ToolPanel.qml" && grep -qF "title: \"GFA Tool\"" "$repo/ToolPanel.qml" && grep -qF "{ id: \"omarchy\", title:" "$repo/ToolPanel.qml"'

app_log="$work/quickshell-load.log"
qs_ipc_available=false
if [[ -x /usr/bin/quickshell ]]; then
QT_QPA_PLATFORM=minimal QT_QPA_PLATFORMTHEME="" QT_STYLE_OVERRIDE=Fusion \
  OMARCHY_TOOL_QUICKSHELL=/usr/bin/quickshell \
  timeout 3 "$repo/bin/gfa-tool-app" >"$app_log" 2>&1 || :
check "app launcher loads its Quickshell configuration" \
  'grep -q "Configuration Loaded" "$app_log" && ! grep -Eq "Failed to load configuration|caused by @" "$app_log"'

# The real app, run through <runner> (a command prefix, or `env` for the
# current profile). Only this run's instances are touched: XDG_RUNTIME_DIR is
# the throwaway one.
app_env=(env QT_QPA_PLATFORM=minimal QT_QPA_PLATFORMTHEME="" QT_STYLE_OVERRIDE=Fusion
  OMARCHY_TOOL_QUICKSHELL=/usr/bin/quickshell)
# app_start <runner>: start it and wait up to 3 s for its first status.
app_start() {
  local out _
  "$1" "${app_env[@]}" "$repo/bin/gfa-tool-app" >>"$work/app-ipc.log" 2>&1 &
  app_pid=$!
  for _ in {1..30}; do
    out=$(/usr/bin/quickshell ipc -p "$repo" call gfa-tool operation 2>/dev/null) || out=''
    [[ $out == *'"busy":false'* && $out == *'"diskTiles":{"'* ]] && return 0
    sleep 0.1
  done
  return 1
}
app_stop() {
  /usr/bin/quickshell kill -p "$repo" >/dev/null 2>&1 || :
  kill "$app_pid" 2>/dev/null || :
  wait "$app_pid" 2>/dev/null || :
}
# app_call <fn> [args...]: what the running app's IPC function returns. The client can
# print a locale warning first; the answer is the last line.
app_call() {
  local out
  out=$(/usr/bin/quickshell ipc -p "$repo" call gfa-tool "$@" 2>/dev/null) || return 1
  printf '%s\n' "${out##*$'\n'}"
}
# app_ipc <runner> <fn>: start the app, call <fn>, stop it.
app_ipc() {
  app_start "$1"
  app_call "$2"
  app_stop
}
if python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$XDG_RUNTIME_DIR/probe" >"$work/socket-probe.log" 2>&1; then
  qs_ipc_available=true
elif ! grep -q 'PermissionError:' "$work/socket-probe.log" || [[ ${OMARCHY_TOOL_REQUIRE_IPC:-0} == 1 ]]; then
  bad "Quickshell IPC requires a working Unix socket"
fi
if "$qs_ipc_available"; then
app_list_all=$(app_ipc env list)
check "app lists available modules in tab order" \
  '[[ $app_list_all == "disk-tiles,exe-icons,exe-proton,proton-saves,cleanup,network-ip,ssh-port,plugins,web-devices,windows-disks,usb-windows" ]]'

# What the launcher relies on, checked on the installed Quickshell: `ipc call`
# fails without an instance and works with one, and -n leaves a running
# instance alone instead of starting a second one.
check "quickshell: ipc call fails when no instance runs" \
  '! /usr/bin/quickshell ipc -p "$repo" call gfa-tool open >/dev/null 2>&1'
app_start env
check "app opens on the System tab" '[[ $(app_call tab) == omarchy ]]'
check "app page IPC selects the tab of the requested module" \
  'app_call page windows-disks >/dev/null && [[ $(app_call tab) == windows ]]'
check "app reopens on the System tab" \
  'app_call close >/dev/null && app_stop && app_start env && app_call open >/dev/null && [[ $(app_call tab) == omarchy ]]'
check "quickshell: ipc call reaches the running instance" \
  '/usr/bin/quickshell ipc -p "$repo" call gfa-tool open >/dev/null 2>&1'
"${app_env[@]}" timeout 3 /usr/bin/quickshell -n -p "$repo" >/dev/null 2>&1
qs_dup=$?
check "quickshell: -n exits at once when the instance runs" \
  '((qs_dup != 124)) && app_call list >/dev/null'
"${app_env[@]}" timeout 3 "$repo/bin/gfa-tool-app" >/dev/null 2>&1
qs_open=$?
check "app launcher on a running app opens it without a second instance" \
  '((qs_open == 0)) && app_call list >/dev/null'
"${app_env[@]}" timeout 3 "$repo/bin/gfa-tool-app" toggle >/dev/null 2>&1
check "app launcher toggle closes the running app" \
  'for _ in {1..30}; do kill -0 "$app_pid" 2>/dev/null || break; sleep 0.1; done; ! kill -0 "$app_pid" 2>/dev/null'
app_stop
else
  echo "skip - Quickshell IPC: sandbox denied Unix socket bind"
fi
else
  echo "skip - Quickshell app and IPC: quickshell is not installed"
fi

check "manifest exposes only the background service" \
  'jq -e ".kinds == [\"service\"] and .entryPoints.service == \"app/PluginService.qml\" and (has(\"barWidget\") | not)" "$repo/manifest.json" >/dev/null'
check "app ships a private Quickshell configuration" \
  '[[ -f $repo/shell.qml && -f $repo/Commons/qmldir && -f $repo/Ui/qmldir ]]'
check "app QML keeps every corner square" \
  'grep -Eq "^[[:space:]]*readonly property int cornerRadius:[[:space:]]*0[[:space:]]*$" "$repo/Commons/Style.qml" && [[ -n $(find "$repo/Ui" -name "*.qml" -print -quit) ]] && radius_lines=$(grep -rEn --include="*.qml" --exclude-dir=.git --exclude-dir=.tmp --exclude-dir=".omarchy-tool-test.*" "^[[:space:]]*radius[[:space:]]*:" "$repo") && [[ -n $radius_lines ]] && ! grep -Ev "radius[[:space:]]*:[[:space:]]*(0|Style\\.cornerRadius)[[:space:]]*$" <<<"$radius_lines"'
check "app color singleton reads the Omarchy theme" \
  'grep -qF "colors.toml" "$repo/Commons/Color.qml"'
check "app color singleton reads shell.toml from both supported theme locations" \
  'grep -qF '\''/.local/state/omarchy/current/theme/shell.toml'\'' "$repo/Commons/Color.qml" && grep -qF '\''/.config/omarchy/current/theme/shell.toml'\'' "$repo/Commons/Color.qml"'
check "app color singleton derives readable muted text" \
  'grep -qF "readonly property color muted: readableBlend(foreground, background" "$repo/Commons/Color.qml" && ! grep -Eq "muted[[:space:]]*=[[:space:]]*values\.muted" "$repo/Commons/Color.qml"'
check "app theme parser retains TOML sections" \
  'grep -qF '\''parseTomlSections'\'' "$repo/Commons/Color.qml" && grep -qF '\''values[section + "." + match[1]]'\'' "$repo/Commons/Color.qml"'
check "app color singleton retries transient state theme failures" \
  'grep -qF "stateRetry.restart()" "$repo/Commons/Color.qml" && grep -qF "stateThemeExists" "$repo/Commons/Color.qml" && grep -qF "configThemeExists" "$repo/Commons/Color.qml" && grep -qF "fallbackCheckPending" "$repo/Commons/Color.qml"'

if [[ ! -x /usr/bin/quickshell ]]; then
  echo "skip - Quickshell theme: quickshell is not installed"
  return 0
fi
theme_probe_log="$work/theme-probe.log"
theme_probe_config="$work/theme-probe-config"
mkdir -p "$theme_probe_config"
ln -s -- "$repo/Commons" "$theme_probe_config/Commons"
ln -s -- "$repo/Ui" "$theme_probe_config/Ui"
cp -- "$repo/tests/theme-probe.qml" "$theme_probe_config/theme-probe.qml"
mkdir -p "$work/omarchy-data"
OMARCHY_PATH="$work/omarchy-data" OMARCHY_TOOL_THEME_FIXTURE="$repo/tests/fixtures/shell-theme.toml" \
  QT_QPA_PLATFORM=minimal QT_QPA_PLATFORMTHEME="" QT_STYLE_OVERRIDE=Fusion \
  timeout 5 /usr/bin/quickshell -p "$theme_probe_config/theme-probe.qml" \
  >"$theme_probe_log" 2>&1 || :
theme_probe=$(sed -n 's/^.*THEME_PROBE=//p' "$theme_probe_log" | tail -n 1)
check "app parses referenced gradient borders and supported color forms" \
  'jq -e '\''
    .popupStops == 3 and .renderedPopupStops == 3 and .renderedMiddleRed == 68 and
    .popupAngle == 45 and .gradientCommentTrimmed and .quotedHash == "keep # inside" and
    .popupFirstAlpha == 32 and .popupMiddleRed == 68 and .popupLastAlpha == 96 and
    .normalRed == 170 and .hoverBlue == 86 and .hoverAlpha == 128 and
    .selectedAlpha == 25 and .hexAlpha == 64 and
    .argbAlpha == 128 and .argbRed == 18 and
    .rgbHexAlpha == 255 and .rgbHexBlue == 86
  '\'' <<<"$theme_probe" >/dev/null'
check "app derives runtime colors after loading shell.toml" \
  'jq -e '\''
    .mutedRed == 166 and
    .selectionRed == 31 and .selectionGreen == 41 and .selectionBlue == 62 and
    .hoverFillRed == 166 and .hoverFillAlpha == 46
  '\'' <<<"$theme_probe" >/dev/null'
check "app renders borders only on their configured edges" \
  'jq -e '\''.selectedBorderCoversCenter == false and .popupBorderCoversCenter == false and .popupBorderCoversEdge == true'\'' <<<"$theme_probe" >/dev/null'
check "app text contrasts with every control state in light and dark palettes" \
  'grep -Fq "CONTRAST_PROBE=[]" "$theme_probe_log"'
check "app keeps retrying missing theme files at a bounded interval" \
  'jq -e '\''.stateRetryInterval == 2000 and .shellRetryInterval == 2000 and .omarchyPresent'\'' \
    <<<"$theme_probe" >/dev/null'

# Plain Arch: no Omarchy and no theme folders, so nothing will ever appear
# to retry for.
OMARCHY_PATH="$work/none" OMARCHY_TOOL_THEME_FIXTURE="" \
  QT_QPA_PLATFORM=minimal QT_QPA_PLATFORMTHEME="" QT_STYLE_OVERRIDE=Fusion \
  timeout 4 /usr/bin/quickshell -p "$theme_probe_config/theme-probe.qml" \
  >"$work/theme-probe-none.log" 2>&1 || :
theme_probe_none=$(sed -n 's/^.*THEME_PROBE=//p' "$work/theme-probe-none.log" | tail -n 1)
check "app stops retrying the theme without Omarchy or theme folders" \
  'jq -e '\''.omarchyPresent == false and .stateRetryRunning == false and .shellRetryRunning == false'\'' \
    <<<"$theme_probe_none" >/dev/null'
