#!/bin/bash
# Check expressions expand through eval, so their variables look unused.
# shellcheck disable=SC2016,SC2034
# The move from omarchy-tool to gfa-tool (v0.0.50): user folders, the old
# command names and the Hyprland window rule. Everything happens under a
# throwaway HOME; the real one is never read or written.
set -uo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d "${OMARCHY_TOOL_TEST_PARENT:-/tmp}/gfa-tool-migrate.XXXXXX") || exit 1
trap 'rm -rf -- "$work"' EXIT
# shellcheck source=tests/command-guards.sh
source "$repo/tests/command-guards.sh"
test_guard_init "$work"
trap 'test_guard_cleanup "$?" "$work"' EXIT

failures=0
check() {
  if eval "$2"; then
    printf 'ok - %s\n' "$1"
  else
    printf 'FAIL - %s\n' "$1"
    failures=$((failures + 1))
  fi
}

# A fresh home for each case: folders only under $work.
unset OMARCHY_TOOL_CONFIG_DIR OMARCHY_TOOL_STATE_DIR
new_home() {
  export HOME="$work/$1"
  export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
  export XDG_CACHE_HOME="$HOME/.cache" XDG_STATE_HOME="$HOME/.local/state"
  mkdir -p -- "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"
  cfg="$XDG_CONFIG_HOME" data="$XDG_DATA_HOME"
}
migrate() { (source "$repo/bin/user-dirs.sh" && user_dirs_migrate); }
# A listing of a tree (names, types, link targets and contents) to prove
# nothing changed.
snapshot() {
  (cd -- "$1" && find . -printf '%p %y %l\n' | LC_ALL=C sort && find . -type f -exec cat -- {} +)
}

# 1. Only the old folders: they move and the old names become links.
new_home only-old
mkdir -p "$cfg/omarchy-tool" "$data/omarchy-tool/disk-tiles"
printf '{"modules":{}}\n' >"$cfg/omarchy-tool/config.json"
printf 'state\n' >"$data/omarchy-tool/disk-tiles/owned.json"
migrate
check "old folders move to gfa-tool with their files" \
  '[[ -d $cfg/gfa-tool && ! -L $cfg/gfa-tool && $(<"$cfg/gfa-tool/config.json") == "{\"modules\":{}}" && $(<"$data/gfa-tool/disk-tiles/owned.json") == state ]]'
check "the old names stay as links to the new folders" \
  '[[ -L $cfg/omarchy-tool && $(readlink -- "$cfg/omarchy-tool") == gfa-tool && -L $data/omarchy-tool && $(readlink -- "$data/omarchy-tool") == gfa-tool ]]'
check "old paths still reach the files" '[[ -f $cfg/omarchy-tool/config.json && -f $data/omarchy-tool/disk-tiles/owned.json ]]'
before=$(snapshot "$HOME")
migrate
check "a second run changes nothing" '[[ $(snapshot "$HOME") == "$before" ]]'

# 2. Only the new folders: nothing to do, no link appears.
new_home only-new
mkdir -p "$cfg/gfa-tool" "$data/gfa-tool"
before=$(snapshot "$HOME")
migrate
check "with only the new folders nothing changes" '[[ $(snapshot "$HOME") == "$before" && ! -e $cfg/omarchy-tool && ! -L $cfg/omarchy-tool ]]'

# 3. Both folders: the new one wins, the old one is left untouched.
new_home both
mkdir -p "$cfg/omarchy-tool" "$cfg/gfa-tool" "$data/omarchy-tool" "$data/gfa-tool"
printf old >"$cfg/omarchy-tool/config.json"
printf new >"$cfg/gfa-tool/config.json"
printf old >"$data/omarchy-tool/file"
before=$(snapshot "$HOME")
migrate
check "with both folders the new one wins and nothing is moved or deleted" \
  '[[ $(snapshot "$HOME") == "$before" && $(<"$cfg/gfa-tool/config.json") == new && $(<"$cfg/omarchy-tool/config.json") == old && ! -L $cfg/omarchy-tool ]]'

# 4. The old name is already a link: it stays, and gfa-tool becomes a link to
# the same folder. A broken old link is left alone.
new_home old-link
mkdir -p "$work/elsewhere" "$work/rel-target"
printf 'mine\n' >"$work/elsewhere/config.json"
ln -s -- "$work/elsewhere" "$cfg/omarchy-tool"
ln -s -- ../../../rel-target "$data/omarchy-tool"
migrate
check "an old name that is a link keeps its target" \
  '[[ $(readlink -- "$cfg/omarchy-tool") == "$work/elsewhere" && $(readlink -- "$data/omarchy-tool") == ../../../rel-target ]]'
check "gfa-tool becomes a link to the same folder" \
  '[[ -L $cfg/gfa-tool && $(readlink -- "$cfg/gfa-tool") == "$work/elsewhere" && $(<"$cfg/gfa-tool/config.json") == mine ]]'
check "a relative old link is resolved from its folder" \
  '[[ -L $data/gfa-tool && $(readlink -f -- "$data/gfa-tool") == $(readlink -f -- "$work/rel-target") ]]'
check "the linked folders are not touched" '[[ $(<"$work/elsewhere/config.json") == mine && -d $work/rel-target && ! -L $work/rel-target ]]'
before=$(snapshot "$HOME")
migrate
check "a second run with old links changes nothing" '[[ $(snapshot "$HOME") == "$before" ]]'
new_home old-link-broken
ln -s -- gfa-tool "$cfg/omarchy-tool"
ln -s -- "$work/missing" "$data/omarchy-tool"
before=$(snapshot "$HOME")
migrate
check "a broken old link is left alone" \
  '[[ $(snapshot "$HOME") == "$before" && ! -e $cfg/gfa-tool && ! -L $cfg/gfa-tool && ! -L $data/gfa-tool ]]'

# 5. The old name is a file: left alone.
new_home old-file
printf 'mine\n' >"$cfg/omarchy-tool"
before=$(snapshot "$HOME")
migrate
check "an old name that is a file is left alone" '[[ $(snapshot "$HOME") == "$before" && ! -e $cfg/gfa-tool ]]'

# 6. A dangling new name (a broken link) is not overwritten.
new_home new-dangling
mkdir -p "$cfg/omarchy-tool"
ln -s -- "$work/missing" "$cfg/gfa-tool"
before=$(snapshot "$HOME")
migrate
check "a broken gfa-tool link is not replaced" '[[ $(snapshot "$HOME") == "$before" && -d $cfg/omarchy-tool && ! -L $cfg/omarchy-tool ]]'

# 7. Folders the environment chose are never migrated.
new_home env-chosen
mkdir -p "$cfg/omarchy-tool" "$data/omarchy-tool"
before=$(snapshot "$HOME")
(export OMARCHY_TOOL_CONFIG_DIR="$work/env-config" OMARCHY_TOOL_STATE_DIR="$work/env-state"; migrate)
check "OMARCHY_TOOL_CONFIG_DIR and STATE_DIR skip the move" '[[ $(snapshot "$HOME") == "$before" ]]'
(export OMARCHY_TOOL_CONFIG_DIR="$work/env-config"; migrate)
check "each override only skips its own folder" '[[ -d $cfg/omarchy-tool && ! -L $cfg/omarchy-tool && -L $data/omarchy-tool && -d $data/gfa-tool ]]'

# The CLI itself, run with a quiet environment: no Omarchy, no VM, no root.
mkdir -p "$work/bin"
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>"%s/hyprctl.log"\n' "$work" >"$work/bin/hyprctl"
printf '#!/bin/bash\nexit 0\n' >"$work/bin/fake-omarchy"
chmod 700 -- "$work/bin/hyprctl" "$work/bin/fake-omarchy"
export PATH="$work/bin:$PATH" OMARCHY_TOOL_PRIV=false OMARCHY_TOOL_VM_PID=""
# A missing command: platform_omarchy only checks that it exists.
export OMARCHY_TOOL_OMARCHY="$work/no-omarchy" OMARCHY_TOOL_COMPOSE="$work/no-compose.yml"
export OMARCHY_TOOL_SHELL_JSON="$work/shell.json" OMARCHY_TOOL_MENU_FILE="$work/menu.jsonc"
export XDG_RUNTIME_DIR="$work/runtime"
mkdir -p -- "$XDG_RUNTIME_DIR"

# 8. The first run of the command does the move.
new_home cli
mkdir -p "$cfg/omarchy-tool" "$data/omarchy-tool"
printf '{"modules":{"cleanup":{"enabled":true}}}\n' >"$cfg/omarchy-tool/config.json"
check "gfa-tool moves the folders on its first run" \
  '"$repo/bin/gfa-tool" modules >/dev/null && [[ -f $cfg/gfa-tool/config.json && -L $cfg/omarchy-tool && -d $data/gfa-tool && -L $data/omarchy-tool ]]'

# 9. The old command names run the new ones.
check "omarchy-tool runs gfa-tool" '[[ $("$repo/bin/omarchy-tool" modules) == $("$repo/bin/gfa-tool" modules) ]]'
mkdir -p "$work/path-bin"
ln -s -- "$repo/bin/omarchy-tool" "$work/path-bin/omarchy-tool"
check "an omarchy-tool link on PATH reaches the tree it points to" '[[ $("$work/path-bin/omarchy-tool" modules) == $("$repo/bin/gfa-tool" modules) ]]'
check "both aliases exec the new commands" \
  'grep -qF "/gfa-tool\" \"\$@\"" "$repo/bin/omarchy-tool" && grep -qF "/gfa-tool-app\" \"\$@\"" "$repo/bin/omarchy-tool-app" && [[ -x $repo/bin/omarchy-tool && -x $repo/bin/omarchy-tool-app ]]'

# 10. Hyprland on Omarchy: the old file and loader go, every other line stays,
# the new loader is added once and the window floats at 560x720.
new_home hypr
hypr="$cfg/hypr"
mkdir -p "$hypr"
printf '%s\n' '{' '  "omarchy-tool": {"command": "omarchy-shell omarchy-tool toggle"},' '  "keep": {}' '}' >"$work/hypr-menu.jsonc"
old_mark="-- Added by omarchy-tool: keyboard shortcuts of its features, loaded only while they exist."
{
  printf '%s\n' '-- my config' 'require("hypr.bindings")'
  printf '\n%s\n%s\n' "$old_mark" \
    'do local path = (os.getenv("XDG_CONFIG_HOME") or os.getenv("HOME") .. "/.config") .. "/hypr/omarchy-tool.lua"; local file = io.open(path, "r"); if file then file:close(); dofile(path) end end'
  printf '%s\n' '-- my last line'
} >"$hypr/hyprland.lua"
printf '%s\n' '-- Written by omarchy-tool.' 'o.bind("SUPER + ALT + U", "old", "x")' >"$hypr/omarchy-tool.lua"
hypr_run() {
  env -u HYPRLAND_INSTANCE_SIGNATURE -u XDG_CURRENT_DESKTOP "$@" OMARCHY_TOOL_HYPR_DIR= \
    OMARCHY_TOOL_MENU_FILE="$work/hypr-menu.jsonc" "$repo/bin/gfa-tool" integrations
}
hypr_run OMARCHY_TOOL_OMARCHY="$work/bin/fake-omarchy"
rule='pcall(function() hl.window_rule({ match = { title = "^GFA Tool$" }, float = true, size = { 560, 720 } }) end)'
check "the old shortcut file and its loader go" \
  '[[ ! -e $hypr/omarchy-tool.lua ]] && ! grep -qF "omarchy-tool" "$hypr/hyprland.lua"'
check "the old menu entry goes without a Hyprland session" \
  '[[ $(<"$work/hypr-menu.jsonc") == $(printf "%s\n" "{" "  \"keep\": {}" "}") ]]'
check "every other line of hyprland.lua stays" \
  '[[ $(grep -vF -e "gfa-tool" "$hypr/hyprland.lua" | grep -v "^$") == $(printf "%s\n" "-- my config" "require(\"hypr.bindings\")" "-- my last line") ]]'
check "gfa-tool.lua has the 560x720 floating rule" 'grep -qxF -- "$rule" "$hypr/gfa-tool.lua"'
check "the new loader is added once" '[[ $(grep -c "/hypr/gfa-tool.lua" "$hypr/hyprland.lua") == 1 ]]'
before=$(snapshot "$hypr")
hypr_run OMARCHY_TOOL_OMARCHY="$work/bin/fake-omarchy"
check "running it again changes nothing" '[[ $(snapshot "$hypr") == "$before" ]]'
# Plain Arch: no rule, so no file and no loader.
hypr_run OMARCHY_TOOL_OMARCHY="$work/no-omarchy"
check "without Omarchy the rule and its loader go" \
  '[[ ! -e $hypr/gfa-tool.lua ]] && [[ $(grep -v "^$" "$hypr/hyprland.lua") == $(printf "%s\n" "-- my config" "require(\"hypr.bindings\")" "-- my last line") ]]'
check "offline integration never calls hyprctl" '[[ ! -e $work/hyprctl.log ]]'

# 11. hyprland.lua is a link (dotfiles): the loader goes from the real file,
# the link stays a link and the real file keeps its mode.
new_home hypr-link
hypr="$cfg/hypr"
mkdir -p "$hypr" "$work/dotfiles"
{
  printf '%s\n' '-- my config' "$old_mark"
  printf '%s\n' 'do local path = "/hypr/omarchy-tool.lua"; dofile(path) end' '-- my last line'
} >"$work/dotfiles/hyprland.lua"
chmod 644 -- "$work/dotfiles/hyprland.lua"
ln -s -- ../../../dotfiles/hyprland.lua "$hypr/hyprland.lua"
(source "$repo/bin/shell-integration.sh" && hypr_loader_remove "$hypr/hyprland.lua" "$old_mark" omarchy-tool.lua)
check "a linked hyprland.lua stays a link to the same file" \
  '[[ -L $hypr/hyprland.lua && $(readlink -- "$hypr/hyprland.lua") == ../../../dotfiles/hyprland.lua ]]'
check "the loader goes from the real file" \
  '[[ $(<"$work/dotfiles/hyprland.lua") == $(printf "%s\n" "-- my config" "-- my last line") ]]'
check "the real file keeps its mode" '[[ $(stat -c %a -- "$work/dotfiles/hyprland.lua") == 644 ]]'
check "no temporary file is left behind" \
  '[[ -z $(find "$work/dotfiles" "$hypr" -name "hyprland.lua.*") ]]'

if ((failures)); then
  printf '%d migration check(s) failed\n' "$failures" >&2
  exit 1
fi
echo 'ok - migration to gfa-tool'
