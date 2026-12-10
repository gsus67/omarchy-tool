# shellcheck shell=bash
# Module: exe-icons. Only the system copy needs privilege; user registration
# and failed-thumbnail cache cleanup stay in the logged-in user's session.
EXE_ICONS_BIN="${OMARCHY_TOOL_EXE_BIN_DIR:-/usr/local/bin}"
EXE_ICONS_FILE="$EXE_ICONS_BIN/omarchy-tool-exe-thumbnailer"
EXE_ICONS_THUMBNAILERS="${OMARCHY_TOOL_THUMBNAILERS_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/thumbnailers}"
EXE_ICONS_ENTRY="$EXE_ICONS_THUMBNAILERS/omarchy-tool-exe.thumbnailer"

# It installs icoutils, so only where bin/distro/ knows the package manager.
exe_icons_available() {
  distro_supported
}

exe_icons_enabled() {
  [[ $(config_get '.modules["exe-icons"].enabled // false') == true ]]
}

exe_icons_installed() {
  local owner=0
  # Scratch installs are deliberately unprivileged, like the udev tests.
  if ((EUID != 0)) && [[ -n ${OMARCHY_TOOL_EXE_BIN_DIR:-} ]]; then
    owner=$EUID
  fi
  [[ -f $EXE_ICONS_FILE && ! -L $EXE_ICONS_FILE &&
     $(stat -c %u -- "$EXE_ICONS_FILE") == "$owner" &&
     $(stat -c %a -- "$EXE_ICONS_FILE") == 755 ]] &&
    cmp -s -- "$TOOL_DIR/bin/exe-thumbnailer" "$EXE_ICONS_FILE"
}

exe_icons_adoptable() {
  bash "$TOOL_DIR/bin/exe-icons.sh" adoptable "$EXE_ICONS_THUMBNAILERS/exe.thumbnailer"
}

exe_icons_apply() {
  local adopt=false status=0
  local marker="$STATE_DIR/exe-icons.icoutils-installed" legacy_entry="$EXE_ICONS_THUMBNAILERS/exe.thumbnailer"
  local -a flags=()
  if exe_icons_enabled; then
    mkdir -p -- "$STATE_DIR"
    if exe_icons_adoptable; then
      adopt=true
      flags=(--adopt)
    fi
    # The thumbnailer is useless without icoutils, so a missing one is repaired.
    if ! exe_icons_installed || [[ $adopt == true ]] || ! distro_package_installed icoutils; then
      # A package that is gone is no longer ours, even if it comes back.
      distro_package_installed icoutils || rm -f -- "$marker"
      operation_progress - 'Instalando icoutils'
      system_run_install "$marker" icoutils -- exe-icons install "${flags[@]}" || status=$?
      ((status == 0)) ||
        fail "$(distro_install_error icoutils "$status" 'no se pudieron instalar los iconos de .exe')"
      if [[ $adopt == true && ! -e $EXE_ICONS_BIN/exe-thumbnailer ]] &&
         grep -qxF -- "Exec=$EXE_ICONS_BIN/exe-thumbnailer %i %o %s" "$legacy_entry"; then
        rm -f -- "$legacy_entry"
      fi
    fi
    mkdir -p -- "$EXE_ICONS_THUMBNAILERS"
    cat >"$EXE_ICONS_ENTRY" <<EOF
[Thumbnailer Entry]
TryExec=$EXE_ICONS_FILE
Exec=$EXE_ICONS_FILE %i %o %s
MimeType=application/x-ms-dos-executable;application/vnd.microsoft.portable-executable;application/x-msdownload;application/x-msi;
EOF
    python3 "$TOOL_DIR/bin/exe-fail-cache.py" "${XDG_CACHE_HOME:-$HOME/.cache}/thumbnails/fail/gnome-thumbnail-factory"
  else
    if system_package_owned "$marker"; then flags=(--owned); fi
    if [[ -e $EXE_ICONS_FILE || -L $EXE_ICONS_FILE || ${#flags[@]} != 0 ]]; then
      operation_progress - 'Quitando icoutils'
      system_run exe-icons remove "${flags[@]}" || fail 'no se pudieron quitar los iconos de .exe'
    fi
    rm -f -- "$EXE_ICONS_ENTRY" "$STATE_DIR/exe-icons.sh" "$STATE_DIR/exe-thumbnailer" "$STATE_DIR/exe-icons.icoutils-installed"
  fi
}

exe_icons_status() {
  local enabled=false applied=false
  exe_icons_enabled && enabled=true
  if [[ $enabled == true ]]; then
    if exe_icons_installed && distro_package_installed icoutils; then applied=true; fi
  elif [[ ! -e $EXE_ICONS_FILE && ! -L $EXE_ICONS_FILE ]] &&
       ! system_package_owned "$STATE_DIR/exe-icons.icoutils-installed"; then
    applied=true
  fi
  jq -n --argjson enabled "$enabled" --argjson applied "$applied" \
    '{enabled: $enabled, applied: $applied, summary: (if $enabled then "Activado" else "Desactivado" end)}'
}

exe_icons_enable() {
  config_update '.modules["exe-icons"].enabled = true'
  exe_icons_apply
}

exe_icons_disable() {
  config_update '.modules["exe-icons"].enabled = false'
  exe_icons_apply
}
