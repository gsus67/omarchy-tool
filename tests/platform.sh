# shellcheck shell=bash
# Sourced by tests/run.sh. Plain Arch with Hyprland: no omarchy command, no
# Windows VM, optional nmcli, and the desktop's own notify-send. arch_run runs a
# command in that profile. kde_run simulates Fedora Plasma with its own home.
# Check expressions expand through eval, so their variables look unused.
# shellcheck disable=SC2016,SC2034,SC2154

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  printf '%s\n' 'Run this test with bash tests/run.sh.' >&2
  exit 1
fi

mkdir -p "$work/arch-bin" "$work/arch/hypr"
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>"%s/arch-notify.log"\n' "$work" >"$work/arch-bin/notify-send"
chmod +x "$work/arch-bin/notify-send"
printf -- '-- plain Hyprland config\nbind = SUPER, Return, exec, kitty\n' >"$work/arch/hypr/hyprland.lua"
cp "$work/arch/hypr/hyprland.lua" "$work/arch-hyprland-original"

arch_path="$work/arch-bin:$test_guard_dir:/usr/bin:/bin"
arch_run() {
  env PATH="$arch_path" \
    OMARCHY_TOOL_OMARCHY="$work/no-omarchy" \
    OMARCHY_TOOL_COMPOSE="$work/no-compose.yml" OMARCHY_TOOL_MENU_FILE="$work/arch/menu.jsonc" \
    OMARCHY_TOOL_SHELL_JSON="$work/arch/shell.json" OMARCHY_TOOL_CONFIG_DIR="$work/arch/config" \
    OMARCHY_TOOL_STATE_DIR="$work/arch/state" OMARCHY_TOOL_APPLICATIONS_DIR="$work/arch/apps" \
    OMARCHY_TOOL_HYPR_DIR="$work/arch/hypr" OMARCHY_TOOL_WINDOWS_SHARED="$work/arch/Windows" "$@"
}
kde_run() {
  env -u HYPRLAND_INSTANCE_SIGNATURE PATH="$arch_path" XDG_CURRENT_DESKTOP=KDE WAYLAND_DISPLAY=wayland-test \
    HOME="$work/kde" XDG_CONFIG_HOME="$work/kde/.config" XDG_DATA_HOME="$work/kde/.local/share" \
    XDG_CACHE_HOME="$work/kde/.cache" XDG_STATE_HOME="$work/kde/.local/state" \
    OMARCHY_TOOL_OMARCHY="$work/no-omarchy" OMARCHY_TOOL_OS_RELEASE="$work/kde/os-release" \
    OMARCHY_TOOL_COMPOSE="$work/no-compose.yml" OMARCHY_TOOL_MENU_FILE="$work/kde/menu.jsonc" \
    OMARCHY_TOOL_CONFIG_DIR="$work/kde/config" OMARCHY_TOOL_STATE_DIR="$work/kde/state" \
    OMARCHY_TOOL_APPLICATIONS_DIR="$work/kde/apps" OMARCHY_TOOL_UDEV_RULES="$work/kde/webhid.rules" \
    OMARCHY_TOOL_HYPR_DIR= "$@"
}
# Mirror the host's nmcli availability without contacting NetworkManager.
arch_nmcli=false
if PATH="/usr/bin:/bin" command -v nmcli >/dev/null 2>&1; then
  arch_nmcli=true
  ln -s -- "$test_guard_dir/reject" "$work/arch-bin/nmcli" || exit 1
fi

# T1: platform and per-module availability.
check "platform: plain Arch checkout" 'arch_run "$tool" status | jq -e ".platform == {omarchy: false, install: \"checkout\", compositor: \"hyprland\", distro: \"arch\", distroName: \"Arch Linux\", distroNotice: \"\"}" >/dev/null'
mkdir -p -- "$work/kde/.config/hypr"
printf '%s\n' 'ID=fedora' 'PRETTY_NAME="Fedora Linux"' >"$work/kde/os-release"
kde_hypr="$work/kde/.config/hypr"
printf '%s\n' '-- existing GFA Tool rules' >"$kde_hypr/gfa-tool.lua"
printf '%s\n' '{' '  "omarchy-tool": {"command": "omarchy-shell omarchy-tool toggle"},' '}' >"$work/kde/menu.jsonc"
check "platform: Fedora KDE reports its compositor" \
  'kde_run "$tool" status | jq -e ".platform | .compositor == \"kde\" and .distro == \"fedora\" and .omarchy == false" >/dev/null'
check "platform: other desktops report the fallback" \
  'kde_run env XDG_CURRENT_DESKTOP=GNOME "$tool" status | jq -e ".platform.compositor == \"other\"" >/dev/null'
check "platform: KDE without Hyprland config writes a launcher and skips Hyprland files" \
  'kde_run "$tool" integrations 2>"$work/kde/err" && [[ ! -s $work/kde/err && ! -e $kde_hypr/hyprland.lua ]] && grep -Fxq "Exec=\"$repo/bin/gfa-tool-app\"" "$work/kde/apps/gfa-tool.desktop" && grep -Fxq -- "-- existing GFA Tool rules" "$kde_hypr/gfa-tool.lua" && grep -Fq "omarchy-shell omarchy-tool toggle" "$work/kde/menu.jsonc"'
check "platform: Omarchy keeps its own Windows manager" '"$tool" status | jq -e ".platform.omarchy and (.modules[\"windows-vm\"].available | not) and ([.modules | del(.[\"windows-vm\"]) | .[].available] | all)" >/dev/null'
check "platform: an unavailable module refuses to enable" '! arch_run "$tool" windows-disks enable 2>"$work/arch-err" && grep -q "no está disponible" "$work/arch-err"'
check "platform: an unavailable module can still be switched off" 'arch_run "$tool" windows-disks disable 2>/dev/null'

# T2: Omarchy-only modules and their shortcuts.
check "platform: Omarchy-only modules are unavailable" 'arch_run "$tool" status | jq -e --argjson nm "$arch_nmcli" "[.modules[\"windows-disks\",\"usb-windows\",\"plugins\",\"network-ip\"].available] == [false,false,false,\$nm]" >/dev/null'
if [[ $(uname -m) == x86_64 ]]; then
  check "platform: Arch offers Windows VM setup" 'arch_run "$tool" status | jq -e ".modules[\"windows-vm\"].available and (.modules[\"windows-vm\"].installed | not)" >/dev/null'
fi
check "platform: plugins never asks a missing omarchy" 'arch_run "$tool" status 2>"$work/arch-err" | jq -e ".modules.plugins.plugins == []" >/dev/null && [[ ! -s $work/arch-err ]]'
mkdir -p "$work/arch/config"
printf '%s\n' '{"modules":{"usb-windows":{"enabled":true,"devices":[]},"windows-disks":{"enabled":true,"disks":[]}}}' >"$work/arch/config/config.json"
arch_run "$tool" apply >/dev/null 2>&1
check "platform: apply leaves Hyprland alone" '[[ ! -e $work/arch/hypr/gfa-tool.lua && ! -e $work/arch/hypr/omarchy-tool.lua ]] && cmp -s "$work/arch/hypr/hyprland.lua" "$work/arch-hyprland-original"'
check "platform: apply leaves no Windows folder or compose record" '[[ ! -e $work/arch/Windows && ! -e $work/arch/state/compose.applied ]]'

# Omarchy user whose VM is gone, with usb-windows still on: its shortcut goes
# on the next apply; the window rule and its loader line stay.
HYPR_LOADER_MARK_TEXT="-- Added by gfa-tool: its window rule and keyboard shortcuts"
f1="$work/focus1"
mkdir -p "$f1/config" "$f1/hypr" "$f1/Windows"
cp "$work/compose-original" "$f1/compose.yml"
cp "$work/hyprland-original" "$f1/hypr/hyprland.lua"
printf '%s\n' '{"modules":{"usb-windows":{"enabled":true,"devices":[]}}}' >"$f1/config/config.json"
f1_run() {
  env OMARCHY_TOOL_CONFIG_DIR="$f1/config" OMARCHY_TOOL_STATE_DIR="$f1/state" OMARCHY_TOOL_HYPR_DIR="$f1/hypr" \
    OMARCHY_TOOL_WINDOWS_SHARED="$f1/Windows" OMARCHY_TOOL_COMPOSE="$f1/${F1_COMPOSE:-compose.yml}" "$@"
}
f1_run "$tool" apply >/dev/null 2>&1
check "platform: with the VM, usb-windows has its shortcut" '[[ ! -e $f1/hypr/omarchy-tool.lua ]] && grep -q "SUPER + ALT + U" "$f1/hypr/gfa-tool.lua" && grep -qF -- "$HYPR_LOADER_MARK_TEXT" "$f1/hypr/hyprland.lua"'
check "platform: on Omarchy the window floats at 560x720" 'grep -qxF "pcall(function() hl.window_rule({ match = { title = \"^GFA Tool\$\" }, float = true, size = { 560, 720 } }) end)" "$f1/hypr/gfa-tool.lua"'
F1_COMPOSE=gone.yml f1_run "$tool" apply >/dev/null 2>&1
check "platform: VM gone, the shortcut goes and the window rule stays" '! grep -q "SUPER + ALT + U" "$f1/hypr/gfa-tool.lua" && grep -q "hl.window_rule" "$f1/hypr/gfa-tool.lua" && [[ $(grep -cF -- "$HYPR_LOADER_MARK_TEXT" "$f1/hypr/hyprland.lua") == 1 ]]'

# T4: the app hides what is not available.
if "$qs_ipc_available"; then
  arch_list=$(app_ipc arch_run list)
  check "platform: the app hides Omarchy-only modules" \
    '[[ ,$arch_list, == *,cleanup,* && ,$arch_list, != *,windows-disks,* && ,$arch_list, != *,usb-windows,* && ,$arch_list, != *,plugins,* ]]'
  if [[ $(uname -m) == x86_64 ]]; then
    check "platform: the app lists Windows VM setup on Arch" '[[ ,$arch_list, == *,windows-vm,* ]]'
  fi
fi

# T3: switches notify through notify-send without Omarchy.
arch_run "$tool" web-devices disable >/dev/null 2>&1
check "platform: notices go through notify-send" 'grep -q -- "-a GFA Tool" "$work/arch-notify.log" && grep -q "Desactivando" "$work/arch-notify.log"'

# T7: a packaged tree leaves the per-user pieces to the package.
pkgtree="$work/pkg tree/omarchy-tool"
mkdir -p "$pkgtree" "$work/arch/apps"
(cd -- "$repo" && git ls-files -z --cached --others --exclude-standard | xargs -0 cp --parents -a -t "$pkgtree" --)
: >"$pkgtree/.packaged"
pkgtool="$pkgtree/bin/gfa-tool"
cat >"$work/arch-bin/kde-quickshell" <<'FAKE'
#!/bin/bash
printf '%s\n' "$*" >>"$KDE_QUICKSHELL_LOG"
[[ $1 != ipc ]]
FAKE
chmod 700 -- "$work/arch-bin/kde-quickshell"
check "platform: KDE opens standalone Quickshell without the Hyprland service" \
  'kde_run env KDE_QUICKSHELL_LOG="$work/kde/quickshell.log" OMARCHY_TOOL_QUICKSHELL="$work/arch-bin/kde-quickshell" "$pkgtree/bin/gfa-tool-app" && diff -u <(printf "%s\n" "ipc -p $pkgtree call gfa-tool open" "-n -p $pkgtree") "$work/kde/quickshell.log"'
printf '%s\n' '{"plugins":[{"id":"other"}],"bar":{"layout":{"left":[{"id":"io.github.gsus67.omarchy-tool"}]}}}' >"$work/arch/shell.json"
cp "$work/arch/shell.json" "$work/arch-shell-original"
check "package: status says package" 'arch_run "$pkgtool" status | jq -e ".platform.install == \"package\"" >/dev/null'
rm -f "$work/arch/apps/gfa-tool.desktop" # the checkout's apply above wrote one
arch_run "$pkgtool" install >/dev/null 2>&1
check "package: install writes no user app entry" '[[ ! -e $work/arch/apps/gfa-tool.desktop && ! -e $work/arch/apps/omarchy-tool.desktop ]]'
check "package: install leaves shell.json alone" 'cmp -s "$work/arch/shell.json" "$work/arch-shell-original"'
printf '%s\n' '[Desktop Entry]' 'Name=GFA Tool' "Exec=\"$work/gone plugin/bin/gfa-tool-app\"" 'Type=Application' >"$work/arch/apps/gfa-tool.desktop"
arch_run "$pkgtool" apply >/dev/null 2>&1
check "package: a user entry to a missing launcher goes" '[[ ! -e $work/arch/apps/gfa-tool.desktop ]]'
printf '%s\n' '[Desktop Entry]' 'Name=GFA Tool' "Exec=\"$repo/bin/gfa-tool-app\"" 'Type=Application' >"$work/arch/apps/gfa-tool.desktop"
arch_run "$pkgtool" apply >/dev/null 2>&1
check "package: a user entry to a live launcher stays" 'grep -qF -- "$repo/bin/gfa-tool-app" "$work/arch/apps/gfa-tool.desktop"'
printf '%s\n' '[Desktop Entry]' 'Name=Omarchy Tool' "Exec=\"$repo/bin/omarchy-tool-app\"" 'Type=Application' >"$work/arch/apps/omarchy-tool.desktop"
printf '%s\n' '[Desktop Entry]' 'Name=Mine' 'Exec=/usr/bin/mine' 'Type=Application' >"$work/arch/apps/mine.desktop"
arch_run "$pkgtool" apply >/dev/null 2>&1
check "package: the v0.0.49 omarchy-tool.desktop goes, other entries stay" '[[ ! -e $work/arch/apps/omarchy-tool.desktop && -f $work/arch/apps/mine.desktop ]]'
rm -f "$work/arch/apps/mine.desktop"
# T9 (focus 4): plain Hyprland without a polkit agent gets told so.
cat >"$work/arch-bin/pkexec" <<'FAKE'
#!/bin/bash
[[ $1 == /usr/bin/bash && $2 == "$OMARCHY_TOOL_SYSTEM_DIR/root.sh" ]] || exit 77
shift 2
case "$*" in
  'webhid 1b1c:2b0d'|'uninstall'|'proton-package remove --owned') ;;
  *) exit 77 ;;
esac
printf 'pkexec\n' >>"$ARCH_AUTH_LOG"
case ${ARCH_TEST_AUTH_RESULT:-no-agent} in
  no-agent) echo "Error executing command as another user: No authentication agent found." >&2; exit 127 ;;
  recover)
    if [[ -f $ARCH_AUTH_LOG.ready ]]; then
      printf 'authorized action\n' >>"$ARCH_AUTH_LOG"
      exit 0
    fi
    ;&
  tty)
    echo "Error creating textual authentication agent: Error opening current controlling terminal for the process ('/dev/tty'): No such device or address" >&2
    exit 127 ;;
  command-failed) echo "operation failed after authorization" >&2; exit 127 ;;
  refused) echo "pkexec: refused here" >&2; exit 126 ;;
  locale) printf "pkexec locale: %s\n" "${LC_ALL:-${LC_MESSAGES:-$LANG}}" >&2; exit 126 ;;
  *) exit 77 ;;
esac
FAKE
chmod +x "$work/arch-bin/pkexec"
cat >"$work/arch-bin/systemctl" <<'FAKE'
#!/bin/bash
[[ $* == '--user start hyprpolkitagent.service' ]] || exit 77
printf 'start agent\n' >>"$ARCH_AUTH_LOG"
touch "$ARCH_AUTH_LOG.ready"
FAKE
chmod +x "$work/arch-bin/systemctl"
export ARCH_AUTH_LOG="$work/arch-auth"
arch_run "$tool" system-helpers reinstall
arch_run "$tool" web-devices add 1b1c:2b0d Keyboard >/dev/null 2>&1
check "polkit: no agent gives a clear error" \
  '! arch_run env OMARCHY_TOOL_PRIV=pkexec "$tool" web-devices enable 2>"$work/arch-err" && grep -q "agente de polkit" "$work/arch-err" && ! grep -q "No authentication agent" "$work/arch-err"'
check "polkit: other pkexec errors pass through as they are" \
  '! arch_run env OMARCHY_TOOL_PRIV=pkexec ARCH_TEST_AUTH_RESULT=refused "$tool" web-devices enable 2>"$work/arch-err" && grep -q "refused here" "$work/arch-err" && ! grep -q "agente de polkit" "$work/arch-err"'
check "polkit: the privileged command inherits the message locale" \
  '! arch_run env OMARCHY_TOOL_PRIV=pkexec ARCH_TEST_AUTH_RESULT=locale LC_MESSAGES=es LANG=C "$tool" web-devices enable 2>"$work/arch-err" && grep -qx "pkexec locale: es" "$work/arch-err"'
check "polkit: Omarchy reports the original message without starting an agent or retrying" \
  ': >"$ARCH_AUTH_LOG"; ! arch_run env -u HYPRLAND_INSTANCE_SIGNATURE LC_ALL=es_ES.UTF-8 WAYLAND_DISPLAY=wayland-test OMARCHY_TOOL_OMARCHY="$OMARCHY_TOOL_OMARCHY" OMARCHY_TOOL_PRIV=pkexec "$tool" web-devices enable 2>"$work/arch-err" && [[ $(<"$ARCH_AUTH_LOG") == pkexec ]] && grep -Fxq "gfa-tool: Falta un agente de polkit: instala y arranca hyprpolkitagent" "$work/arch-err"'
auth_retry_log=$(printf 'pkexec\nstart agent\npkexec')
auth_success_log=$(printf '%s\nauthorized action' "$auth_retry_log")
check "polkit: a Wayland session with Hyprland config starts the missing agent without the signature" \
  ': >"$ARCH_AUTH_LOG"; arch_run env -u HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY=wayland-test OMARCHY_TOOL_PRIV=pkexec ARCH_TEST_AUTH_RESULT=recover "$tool" web-devices enable && [[ $(<"$ARCH_AUTH_LOG") == "$auth_success_log" ]]'
check "polkit: an agent that still cannot authenticate gives translated instructions after one retry" \
  ': >"$ARCH_AUTH_LOG"; ! arch_run env WAYLAND_DISPLAY=wayland-test LANG=C OMARCHY_TOOL_PRIV=pkexec ARCH_TEST_AUTH_RESULT=tty "$tool" web-devices enable 2>"$work/arch-err" && [[ $(<"$ARCH_AUTH_LOG") == "$auth_retry_log" ]] && grep -Fq "No polkit agent is available" "$work/arch-err" && ! grep -Fq /dev/tty "$work/arch-err"'
kde_run "$tool" web-devices add 1b1c:2b0d Keyboard >/dev/null 2>&1
check "polkit: KDE reports a missing desktop agent without attempting to start Hyprland's" \
  ': >"$ARCH_AUTH_LOG"; ! kde_run env LANG=C OMARCHY_TOOL_PRIV=pkexec ARCH_TEST_AUTH_RESULT=tty "$tool" web-devices enable 2>"$work/kde/err" && [[ $(<"$ARCH_AUTH_LOG") == pkexec ]] && grep -Fq "No polkit agent is available" "$work/kde/err" && ! grep -Fq hyprpolkitagent "$work/kde/err"'
for auth_result in refused command-failed; do
  check "polkit: $auth_result never starts another agent or retries" \
    ': >"$ARCH_AUTH_LOG"; ! arch_run env WAYLAND_DISPLAY=wayland-test OMARCHY_TOOL_PRIV=pkexec ARCH_TEST_AUTH_RESULT="$auth_result" "$tool" web-devices enable 2>"$work/arch-err" && [[ $(<"$ARCH_AUTH_LOG") == pkexec ]]'
done
# The copies that outlive the plugin ask for the password the same way.
u11="$work/u11"
mkdir -p "$u11/state/exe-proton"
: >"$u11/state/compose.applied"
check "polkit: uninstall without an agent says so and keeps its state" \
  '! arch_run env OMARCHY_TOOL_PRIV=pkexec OMARCHY_TOOL_STATE_DIR="$u11/state" OMARCHY_TOOL_CONFIG_DIR="$u11/config" bash "$repo/bin/uninstall.sh" 2>"$work/arch-err" && grep -q "agente de polkit" "$work/arch-err" && ! grep -q "No authentication agent" "$work/arch-err" && [[ -f $u11/state/compose.applied ]]'
cp -- "$repo/bin/exe-proton-cleanup.sh" "$u11/state/exe-proton/cleanup.sh"
arch_run env OMARCHY_TOOL_STATE_DIR="$u11/state" "$tool" install
: >"$u11/state/exe-proton/umu-installed"
check "polkit: Proton cleanup without an agent says so and keeps its record" \
  '! arch_run env OMARCHY_TOOL_PRIV=pkexec bash "$u11/state/exe-proton/cleanup.sh" 2>"$work/arch-err" && grep -q "agente de polkit" "$work/arch-err" && ! grep -q "No authentication agent" "$work/arch-err" && [[ -f $u11/state/exe-proton/umu-installed ]]'
check "polkit: cached Proton cleanup detects Omarchy without platform.sh" \
  ': >"$ARCH_AUTH_LOG"; ! arch_run env LC_ALL=C.UTF-8 WAYLAND_DISPLAY=wayland-test OMARCHY_TOOL_OMARCHY="$OMARCHY_TOOL_OMARCHY" OMARCHY_TOOL_PRIV=pkexec bash "$u11/state/exe-proton/cleanup.sh" 2>"$work/arch-err" && [[ $(<"$ARCH_AUTH_LOG") == pkexec && -f $u11/state/exe-proton/umu-installed ]] && grep -Fxq "gfa-tool: A polkit agent is missing: install and start hyprpolkitagent" "$work/arch-err"'
rm -f "$work/arch-bin/pkexec" "$work/arch-bin/systemctl"

arch_guard_check() {
  local cmd rc
  for cmd in pkexec sudo docker docker-compose pacman systemctl udevadm mount; do
    [[ $(arch_run bash -c 'type -P -- "$1"' _ "$cmd") == "$test_guard_dir/$cmd" ]] || return 1
    rc=0
    arch_run env OMARCHY_TOOL_TEST_GUARD_LOG="$work/arch-guard-probe" "$cmd" 2>/dev/null || rc=$?
    [[ $rc == 125 ]] || return 1
  done
  diff -u <(printf '%s\n' pkexec sudo docker docker-compose pacman systemctl udevadm mount) "$work/arch-guard-probe"
}
check "platform: replacement PATH rejects system commands with no fixture" 'arch_guard_check'
check "polkit: a missing fixture blocks a privileged backend request" \
  '[[ $(arch_run bash -c "type -P pkexec") == "$test_guard_dir/pkexec" ]] &&
   ! arch_run env OMARCHY_TOOL_PRIV=pkexec OMARCHY_TOOL_TEST_GUARD_LOG="$work/arch-pkexec-probe" "$tool" web-devices enable 2>"$work/arch-err" &&
   grep -qxF pkexec "$work/arch-pkexec-probe" && grep -qF "Missing test fixture for pkexec" "$work/arch-err"'
check "fake privilege runner rejects an unmapped absolute system command" \
  'OMARCHY_TOOL_TEST_GUARD_LOG="$work/absolute-command-probe" "$fake_system_priv" /usr/bin/pacman; [[ $? == 77 && -s $work/absolute-command-probe ]]'

# Focus 3: the plugin goes, the package stays; the state is the package's.
check "package: removing the plugin keeps the package's state" \
  'arch_run env OMARCHY_TOOL_PACKAGE_DIR="$pkgtree" bash "$work/arch/state/uninstall.sh" "$work/gone-plugin" && [[ -d $work/arch/state ]]'
coexist="$work/coexist"
remaining="$coexist/omarchy/plugins/io.github.gsus67.omarchy-tool"
mkdir -p "$remaining"
(cd -- "$repo" && git ls-files -z --cached --others --exclude-standard | xargs -0 cp --parents -a -t "$remaining" --)
check "package uninstall keeps shared configuration when a plugin remains" \
  'arch_run env -u OMARCHY_TOOL_PLUGINS_DIR XDG_CONFIG_HOME="$coexist" OMARCHY_TOOL_PACKAGE_DIR="$pkgtree" "$pkgtool" uninstall && [[ -f $work/arch/config/config.json && -d $work/arch/state ]]'
mkdir -p "$work/linked-home"
ln -s -- "$coexist" "$work/linked-home/.config"
check "platform: a plugin under a linked ~/.config is detected through either config path" \
  'arch_run env -u XDG_CONFIG_HOME HOME="$work/linked-home" "$remaining/bin/gfa-tool" status | jq -e '\''.platform.install == "plugin"'\'' >/dev/null && arch_run env XDG_CONFIG_HOME="$work/linked-home/.config" "$remaining/bin/omarchy-tool" status | jq -e '\''.platform.install == "plugin"'\'' >/dev/null'
printf '%s\n' '{"plugins":[{"id":"omarchy-tool"},{"id":"io.github.gsus67.omarchy-tool"}],"bar":{"layout":{"left":[{"id":"omarchy-tool"}]}}}' >"$work/arch/shell.json"
check "plugin removal accepts a trailing slash and removes the legacy id only" \
  'arch_run env -u OMARCHY_TOOL_PLUGINS_DIR XDG_CONFIG_HOME="$coexist" bash "$work/arch/state/uninstall.sh" "$coexist/omarchy/plugins/omarchy-tool/" && jq -e '\''.plugins == [{id:"io.github.gsus67.omarchy-tool"}] and .bar.layout.left == []'\'' "$work/arch/shell.json" >/dev/null'
mkdir -p "$work/arch/config" "$work/arch/apps"
printf "%s\n" '{"modules":{"usb-windows":{"enabled":true}}}' >"$work/arch/config/config.json"
printf "%s\n" '{"plugins":[{"id":"io.github.gsus67.omarchy-tool"},{"id":"other"}],"bar":{"layout":{"left":[{"id":"io.github.gsus67.omarchy-tool"}]}}}' >"$work/arch/shell.json"
arch_run "$pkgtool" install
printf "%s\n" '[Desktop Entry]' "Exec=\"$work/gone-plugin/bin/gfa-tool-app\"" >"$work/arch/apps/gfa-tool.desktop"
printf "%s\n" '[Desktop Entry]' "Exec=\"$work/gone-plugin/bin/omarchy-tool-app\"" >"$work/arch/apps/omarchy-tool.desktop"
check "plugin removal with package re-points the USB shortcut and drops stale app and shell references" \
  'arch_run env OMARCHY_TOOL_OMARCHY="$OMARCHY_TOOL_OMARCHY" OMARCHY_TOOL_COMPOSE="$work/compose-original" OMARCHY_TOOL_PACKAGE_DIR="$pkgtree" bash "$work/arch/state/uninstall.sh" "$work/gone-plugin" && [[ -f $work/arch/config/config.json && ! -e $work/arch/apps/gfa-tool.desktop && ! -e $work/arch/apps/omarchy-tool.desktop && ! -e $work/arch/hypr/omarchy-tool.lua ]] && grep -qF "/bin/gfa-tool usb-windows" "$work/arch/hypr/gfa-tool.lua" && ! grep -qF gone-plugin "$work/arch/hypr/gfa-tool.lua" && jq -e ".plugins == [{id:\"other\"}] and .bar.layout.left == []" "$work/arch/shell.json" >/dev/null'
