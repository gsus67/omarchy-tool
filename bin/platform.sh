# shellcheck shell=bash
# Where omarchy-tool runs: Omarchy or plain Arch with Hyprland, and how this
# tree got there (Omarchy plugin, system package or a plain checkout).
# Sourced by bin/omarchy-tool.

# Omarchy is there while its `omarchy` command is.
platform_omarchy() {
  command -v "${OMARCHY_TOOL_OMARCHY:-omarchy}" >/dev/null 2>&1
}

# plugin: under Omarchy's plugin folder. package: a tree staged by
# packaging/stage.sh (it leaves .packaged). checkout: anything else.
platform_install() {
  local config_home candidate id
  id=$(jq -r '.id // empty' "$TOOL_DIR/manifest.json" 2>/dev/null || true)
  if [[ -n $id ]]; then
    for config_home in "${XDG_CONFIG_HOME:-$HOME/.config}" "$HOME/.config"; do
      candidate=$(realpath -e -- "$config_home/omarchy/plugins/$id" 2>/dev/null) || continue
      if [[ $TOOL_DIR == "$candidate" ]]; then
        echo plugin
        return
      fi
    done
  fi
  if [[ -e $TOOL_DIR/.packaged ]]; then
    echo package
  else
    echo checkout
  fi
}

# tool_notify <urgency> <title> <message>: Omarchy's notifier on Omarchy, the
# desktop's notify-send elsewhere, nothing if neither is there. Never blocks.
tool_notify() {
  local urgency=$1 title=$2 message=$3
  if platform_omarchy && command -v omarchy-notification-send >/dev/null 2>&1; then
    timeout 3 omarchy-notification-send --app-name "Omarchy Tool" -u "$urgency" \
      "$title" "$message" >/dev/null 2>&1 || true
  elif command -v notify-send >/dev/null 2>&1; then
    timeout 3 notify-send -a "Omarchy Tool" -u "$urgency" -- "$title" "$message" >/dev/null 2>&1 || true
  fi
  return 0
}

# module_available <name>: a module offers <name>_available when it only
# works on some systems. Without one it is always available.
module_available() {
  local fn
  fn=$(module_fn "$1" available)
  has_fn "$fn" || return 0
  "$fn"
}
