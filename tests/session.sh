# shellcheck shell=bash disable=SC2016,SC2034,SC2154
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  printf '%s\n' 'Run this test with bash tests/run.sh.' >&2
  exit 1
fi

session_test="$work/session-test"
if [[ -x /usr/bin/quickshell ]]; then
mkdir -p "$session_test/plugin/app"
sed 's/interval: 2 \* 60 \* 1000/interval: 40/' "$repo/app/PluginService.qml" >"$session_test/plugin/app/PluginService.qml"
cat >"$session_test/plugin/shell.qml" <<'EOF'
import Quickshell
import "app" as App
ShellRoot { App.PluginService {} }
EOF
mkdir -p "$session_test/plugin/bin"
cat >"$session_test/plugin/bin/gfa-tool" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >>"$SESSION_TEST_LOG"
if [[ $1 == session ]]; then exec sleep 30; fi
EOF
cat >"$session_test/plugin/bin/gfa-tool-app" <<'EOF'
#!/bin/bash
printf 'window %s\n' "$*" >>"$SESSION_TEST_LOG"
EOF
chmod +x "$session_test/plugin/bin/"*
SESSION_TEST_LOG="$session_test/plugin.log" "${app_env[@]}" /usr/bin/quickshell -p "$session_test/plugin" >"$session_test/qs.log" 2>&1 &
session_pid=$!
check "plugin service starts the session worker before any window opens" \
  'wait_for "$session_test/plugin.log" "^session$" && grep -qx install "$session_test/plugin.log" && ! grep -q "^window " "$session_test/plugin.log"'
check "plugin service schedules auto-update independently of the window" \
  'wait_for "$session_test/plugin.log" "^self-update$"'
kill "$session_pid" 2>/dev/null || :
wait "$session_pid" 2>/dev/null || :
else
  echo "skip - Quickshell plugin service: quickshell is not installed"
fi

session_compose="$session_test/compose.yml"
mkdir -p "$session_test/config" "$session_test/Windows"
cp -- "$work/compose-original" "$session_compose"
printf '%s\n' '{"modules":{"usb-windows":{"enabled":true,"devices":[{"id":"093a:822a","name":"Mouse"}]}}}' >"$session_test/config/config.json"
mkdir -p "$session_test/bin"
cat >"$session_test/bin/pgrep" <<'EOF'
#!/bin/bash
[[ $1 == -f && $2 == '^qemu-system-x86_64 '* && -s $SESSION_VM_PID_FILE ]] || exit 1
cat -- "$SESSION_VM_PID_FILE"
EOF
cat >"$session_test/bin/privileged" <<'EOF'
#!/bin/bash
[[ $1 == /usr/bin/bash ]] || exit 77
case $2 in
  "$SESSION_PACKAGE/bin/root/root.sh" | "$OMARCHY_TOOL_SYSTEM_DIR/root.sh") ;;
  *) exit 77 ;;
esac
case $3 in
  compose-edit) exec "$@" ;;
  usb-live)
    if [[ $(<"$SESSION_VM_PID_FILE") == 4241 ]]; then
      echo 'USB authorization cancelled' >&2
      exit 126
    fi
    printf '%s %s\n' "$4" "$5" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$session_test/bin/pgrep" "$session_test/bin/privileged"
session_run() {
  local arch_path="$session_test/bin:$arch_path"
  arch_run env -u OMARCHY_TOOL_VM_PID \
    SESSION_VM_PID_FILE="$session_test/vm-pid" OMARCHY_TOOL_VM_STARTED="$(($(date +%s) + 60))" \
    OMARCHY_TOOL_PRIV="$session_test/bin/privileged" \
    SESSION_PACKAGE="$pkgshare" OMARCHY_TOOL_SYSTEM_DIR="$session_test/system" \
    OMARCHY_TOOL_COMPOSE="$session_compose" OMARCHY_TOOL_CONFIG_DIR="$session_test/config" \
    OMARCHY_TOOL_STATE_DIR="$session_test/state" OMARCHY_TOOL_WINDOWS_SHARED="$session_test/Windows" \
    OMARCHY_TOOL_HYPR_DIR="$session_test/no-hypr" "$@"
}
session_run timeout 25 "$pkgroot/usr/bin/gfa-tool" session >"$session_test/worker.log" 2>&1 &
session_pid=$!
session_request="$session_test/Windows/Omarchy Tool/Periféricos/.devolver-usb"
for _ in {1..50}; do [[ -d ${session_request%/*} ]] && break; sleep 0.1; done
check "package session applies the saved USB module without a window" \
  '[[ -x $session_test/state/uninstall.sh && -d ${session_request%/*} ]] || { cat "$session_test/worker.log"; false; }'
printf '4241\n' >"$session_test/vm-pid"
check "package session attempts USB synchronization for the first VM" \
  'wait_for "$session_test/worker.log" "^USB authorization cancelled$"'
sleep 3
check "package session does not retry failed sync-live for the same VM" \
  '[[ $(grep -cxF "USB authorization cancelled" "$session_test/worker.log") == 1 ]]'
printf '4242\n' >"$session_test/vm-pid"
check "package session hands the saved device to a newly started VM without a window" \
  'wait_for "$session_test/worker.log" "^attach 093a:822a$"'
if [[ -d ${session_request%/*} ]]; then touch -- "$session_request"; fi
session_request_handled() {
  local _
  for _ in {1..50}; do
    if [[ ! -e $session_request ]] && jq -e '.modules["usb-windows"].devices == []' "$session_test/config/config.json" >/dev/null; then
      return 0
    fi
    sleep 0.1
  done
  return 1
}
check "package session handles the Windows return request without a window" \
  'session_request_handled'
# The worker exits once its binary disappears on package removal.
mv -- "$pkgshare/bin/gfa-tool" "$session_test/packaged-tool"
wait "$session_pid" 2>/dev/null
session_exit=$?
mv -- "$session_test/packaged-tool" "$pkgshare/bin/gfa-tool"
check "package session exits when the package was removed" '((session_exit == 0))'

if [[ ! -x /usr/bin/quickshell ]]; then
  echo "skip - module pages and window lifecycle: quickshell is not installed"
  return 0
fi

# Exercise the real Quickshell window with a controlled backend. Drive the
# same QML signals delivered by a compositor close and keyboard Esc.
window_test="$session_test/window"
mkdir -p "$window_test/bin"
cp -a -- "$repo/Commons" "$repo/Ui" "$repo/modules" "$repo/i18n" "$repo/shell.qml" "$window_test/"
cat >"$window_test/lifecycle.inc" <<'EOF'
    Timer {
      property string scenario: Quickshell.env("WINDOW_TEST_SCENARIO")
      property bool started: false
      property int step: 0
      readonly property var pages: root.modules.filter(module => module.source)
      running: true
      repeat: true
      interval: 200
      onTriggered: {
        if (scenario === "kde") {
          if (root.status.platform && root.translations.en) {
            console.log("KDE_WINDOW " + panelWindow.width + "x" + panelWindow.height
              + " visible=" + panelWindow.visible)
            console.log("KDE_NOTICE " + compositorNotice.visible + " " + compositorNotice.text)
            root.close()
          }
          return
        }
        if (scenario === "pages") {
          if (step > 0) {
            var page = pages[step - 1]
            var loaded = modulePage.status === Loader.Ready && modulePage.item && modulePage.item.tool === root
            console.log("PAGE_PROBE " + page.id + " " + (loaded ? "ready" : "failed"))
          }
          if (step === pages.length) root.close()
          else root.openModule(pages[step++])
          return
        }
        if (scenario === "stderr") {
          if (root.busy) return
          if (step === 0) root.run(["stderr-ok"])
          if (step === 1) {
            console.log("STDERR_PROBE success=" + JSON.stringify(root.error))
            root.run(["stderr-fail"])
          }
          if (step === 2) {
            console.log("STDERR_PROBE failure=" + JSON.stringify(root.error))
            root.close()
          }
          step++
          return
        }
        if (scenario === "rdp") {
          if (step === 0) {
            root.runRdp("Tester", "fixture RDP input")
            step++
          } else if (root.rdpRunning && step === 1) {
            root.close()
            console.log("RDP_PROBE visible=" + root.opened)
            step++
          }
          return
        }
        if (!started && scenario !== "idle") {
          started = true
          root.run(["disk-tiles", "enable"])
          root.run(["first-followup"])
          root.run(["last-followup"])
          return
        }
        stop()
        if (scenario === "toggle") root.toggle()
        else if (scenario === "escape") keyCatcher.closeRequested()
        else panelWindow.closed()
        console.log("WINDOW_PROBE busy=" + root.busy + " visible=" + root.opened)
      }
    }
EOF
sed -e "/id: panelWindow/r $window_test/lifecycle.inc" \
  -e '/\/\/ A Loader/i\              id: modulePage' "$repo/ToolPanel.qml" >"$window_test/ToolPanel.qml"
cat >"$window_test/bin/gfa-tool" <<'EOF'
#!/bin/bash
case $1 in
  status)
    compositor=hyprland
    [[ ${XDG_CURRENT_DESKTOP:-} == KDE && -z ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && compositor=kde
    printf '{"platform":{"compositor":"%s"},"modules":{"disk-tiles":{"enabled":false},"windows-vm":{"available":true,"installed":true,"running":true}}}\n' "$compositor" ;;
  stderr-ok) echo 'Vacuuming done' >&2 ;;
  stderr-fail) echo 'gfa-tool: Permission denied' >&2; exit 1 ;;
  cleanup) echo '{"categories":[]}' ;;
  exe-proton) echo '{"groups":[]}' ;;
  windows-vm)
    [[ $* == 'windows-vm rdp Tester --stdin' ]] || exit 1
    IFS= read -r -t 3 input && [[ $input == 'fixture RDP input' ]] || exit 1
    printf 'rdp stdin verified\n' >>"$WINDOW_TEST_LOG"
    for _ in {1..100}; do [[ -e $WINDOW_RELEASE ]] && exit 0; sleep 0.05; done
    exit 1 ;;
  disk-tiles)
    echo started >>"$WINDOW_TEST_LOG"
    for _ in {1..100}; do [[ -e $WINDOW_RELEASE ]] && break; sleep 0.05; done
    echo finished >>"$WINDOW_TEST_LOG" ;;
  *) echo "$1" >>"$WINDOW_TEST_LOG" ;;
esac
EOF
chmod +x "$window_test/bin/gfa-tool"
export WINDOW_TEST_LOG="$session_test/actions.log" WINDOW_RELEASE="$session_test/window-release"
window_log="$session_test/window.log"
window_start() {
  local scenario=$1 config=$2
  shift 2
  env "$@" WINDOW_TEST_SCENARIO="$scenario" "${app_env[@]}" /usr/bin/quickshell -p "$config" >"$window_log" 2>&1 &
  app_pid=$!
}
window_exited() {
  local _
  for _ in {1..50}; do
    kill -0 "$app_pid" 2>/dev/null || { wait "$app_pid"; return; }
    sleep 0.1
  done
  return 1
}
window_stop() {
  kill "$app_pid" 2>/dev/null || :
  wait "$app_pid" 2>/dev/null || :
}
window_pages_loaded() {
  if window_exited && ! grep -Eq "PAGE_PROBE .* failed|Failed to load configuration|ReferenceError:|TypeError:|Unable to assign" "$window_log" &&
    [[ $(grep -c "PAGE_PROBE .* ready" "$window_log") == $(find "$repo/modules" -maxdepth 1 -name "*.qml" | wc -l) ]]; then
    return 0
  fi
  cat "$window_log"
  return 1
}
window_start kde "$window_test" -u HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP=KDE LC_ALL=C
check "KDE shows a 560x720 window and the translated compositor notice" \
  'if window_exited && grep -qF "KDE_WINDOW 560x720 visible=true" "$window_log" &&
    grep -qF "KDE_NOTICE true Hyprland keyboard shortcuts and window rules are disabled." "$window_log"; then true; else cat "$window_log"; false; fi'
window_stop

window_start pages "$window_test"
check "the window instantiates every module page" 'window_pages_loaded'
window_stop

shell_theme_dir=/usr/share/omarchy/shell
if [[ -f $shell_theme_dir/Commons/qmldir && -f $shell_theme_dir/Ui/qmldir ]]; then
  window_host="$session_test/host"
  mkdir -p "$window_host/bin"
  ln -s -- "$shell_theme_dir/Commons" "$shell_theme_dir/Ui" "$window_host/"
  cp -a -- "$window_test" "$window_host/plugin"
  cat >"$window_host/bin/hyprctl" <<'EOF'
#!/bin/bash
case "$*" in
  '-j getoption decoration:rounding') echo '{"int":0}' ;;
  '-j getoption animations:enabled') echo '{"int":1}' ;;
  '-j getoption general:gaps_out') echo '{"css":"10 10 10 10"}' ;;
  *) exit 77 ;;
esac
EOF
  chmod 700 "$window_host/bin/hyprctl"
  cat >"$window_host/shell.qml" <<'EOF'
import QtQuick
import Quickshell
import qs.Commons as Host
import "plugin" as Plugin

ShellRoot {
  Plugin.ToolPanel {
    windowBackground: Host.Color.popups.background
    barForeground: Host.Color.popups.text
  }
}
EOF
  PATH="$window_host/bin:$PATH" window_start pages "$window_host"
  check "the window instantiates every page inside an Omarchy shell configuration" 'window_pages_loaded'
  window_stop
fi

window_start stderr "$window_test"
check "the window displays stderr only for a failed action" \
  'if window_exited && grep -qF '\''STDERR_PROBE success=""'\'' "$window_log" && grep -qF '\''STDERR_PROBE failure="Permission denied"'\'' "$window_log"; then true; else cat "$window_log"; false; fi'
window_stop
window_start rdp "$window_test"
check "the Windows VM form sends the RDP password on stdin" \
  'wait_for "$WINDOW_TEST_LOG" "rdp stdin verified"'
check "closing the panel keeps the RDP session alive" \
  'wait_for "$window_log" "RDP_PROBE visible=false" && kill -0 "$app_pid"'
touch -- "$WINDOW_RELEASE"
check "the closed panel exits when RDP ends" 'window_exited'
window_stop
for close_method in toggle escape compositorClose; do
  rm -f -- "$WINDOW_TEST_LOG" "$WINDOW_RELEASE"
  window_start "$close_method" "$window_test"
  check "$close_method hides the window while leaving its action alive" \
    'wait_for "$window_log" "WINDOW_PROBE busy=true visible=false" && grep -qx started "$WINDOW_TEST_LOG" && kill -0 "$app_pid"'
  touch -- "$WINDOW_RELEASE"
  check "$close_method waits for the action and queue before leaving" \
    'if window_exited && [[ $(cat "$WINDOW_TEST_LOG") == $'\''started\nfinished\nfirst-followup\nlast-followup'\'' ]]; then true; else cat "$WINDOW_TEST_LOG" "$window_log"; false; fi'
  window_stop
done
window_start idle "$window_test"
check "the compositor close signal exits an idle window" \
  'wait_for "$window_log" "WINDOW_PROBE busy=false visible=false" && window_exited'
window_stop
