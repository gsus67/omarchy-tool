# shellcheck shell=bash
# Module: plugins
#
# Turns installed Omarchy plugins on and off from the panel, through Omarchy's
# own `omarchy plugin enable|disable`. The list comes from `omarchy plugin
# list`, so any plugin added later shows up by itself. Built-in plugins and
# Omarchy Tool itself are left out. A full bar (kind "bar") has no off state
# in Omarchy, only `omarchy bar use` to pick another, so it is listed without
# a switch.
#
# Turning a bar widget off drops it from the bar layout, so its place
# (section and position) is remembered first and handed back to `omarchy
# plugin enable` when it is turned on again. Nothing is written outside our
# own config. It changes nothing by itself, so it has no on/off switch.
# Only on Omarchy: without the `omarchy` command it is hidden and lists nothing.

PLUGINS_OMARCHY="${OMARCHY_TOOL_OMARCHY:-omarchy}"
PLUGINS_SHELL_JSON="${OMARCHY_TOOL_SHELL_JSON:-${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/shell.json}"

plugins_available() {
  command -v "$PLUGINS_OMARCHY" >/dev/null 2>&1
}

plugins_self_id() {
  jq -r '.id // empty' "$TOOL_DIR/manifest.json" 2>/dev/null
}

# Installed third-party plugins except this one, as JSON.
plugins_list_json() {
  local self
  plugins_available || { echo '[]'; return 0; }
  self=$(plugins_self_id)
  "$PLUGINS_OMARCHY" plugin list --json 2>/dev/null |
    jq -c --arg self "$self" '[.[] | select(.firstParty != true and .id != $self)
      | {id, name, kinds, enabled: (.enabled == true),
         toggleable: ((.kinds | index("bar") | not) and .canDisable != false)}] | sort_by(.name | ascii_downcase)' 2>/dev/null ||
    echo '[]'
}

plugins_known() {
  plugins_list_json | jq -e --arg id "$1" 'any(.[]; .id == $id)' >/dev/null
}

plugins_toggleable() {
  plugins_list_json | jq -e --arg id "$1" 'any(.[]; .id == $id and .toggleable)' >/dev/null
}

# Where a widget sits in the bar right now: {"section": "right", "index": 2}.
plugins_placement() {
  [[ -f $PLUGINS_SHELL_JSON ]] || return 0
  jq -c --arg id "$1" '
    first(.bar.layout // {} | to_entries[] | .key as $section
      | .value | to_entries[] | select(.value.id == $id)
      | {section: $section, index: .key}) // empty' "$PLUGINS_SHELL_JSON" 2>/dev/null
}

plugins_apply() { :; }

plugins_status() {
  jq -n --argjson plugins "$(plugins_list_json)" '{enabled: true, applied: true, plugins: $plugins}'
}

# on <plugin-id>
plugins_on() {
  local id=${1:-} placement section index args=()
  [[ -n $id ]] || fail "usage: omarchy-tool plugins on <plugin-id>"
  plugins_known "$id" || fail "$(tool_text 'plugin desconocido: %1' "$id")"
  plugins_toggleable "$id" || fail "$(tool_text '%1 no se puede activar o desactivar' "$id")"
  placement=$(config_get -c '.modules.plugins.placements[$id] // empty' --arg id "$id")
  if [[ -n $placement ]]; then
    section=$(jq -r '.section // empty' <<<"$placement")
    index=$(jq -r '.index // empty' <<<"$placement")
    [[ $section =~ ^(left|center|right)$ ]] && args+=(--section "$section")
    [[ -n $section && $index =~ ^[0-9]+$ ]] && args+=(--index "$index")
  fi
  "$PLUGINS_OMARCHY" plugin enable "$id" "${args[@]}" >/dev/null ||
    fail "$(tool_text 'no se pudo activar %1' "$id")"
}

# off <plugin-id>
plugins_off() {
  local id=${1:-} placement
  [[ -n $id ]] || fail "usage: omarchy-tool plugins off <plugin-id>"
  plugins_known "$id" || fail "$(tool_text 'plugin desconocido: %1' "$id")"
  plugins_toggleable "$id" || fail "$(tool_text '%1 no se puede activar o desactivar' "$id")"
  placement=$(plugins_placement "$id")
  if [[ -n $placement ]]; then
    config_update '.modules.plugins.placements[$id] = $placement' --arg id "$id" --argjson placement "$placement"
  fi
  "$PLUGINS_OMARCHY" plugin disable "$id" >/dev/null ||
    fail "$(tool_text 'no se pudo desactivar %1' "$id")"
}
