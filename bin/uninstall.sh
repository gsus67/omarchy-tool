#!/bin/bash

# Removes every trace omarchy-tool leaves outside its plugin folder. `omarchy
# plugin remove` never runs plugin code, so `omarchy-tool apply` copies this
# script to $STATE_DIR; the service calls it once its plugin folder is gone.
# With --from-tree the CLI identifies the installation being removed.

((EUID != 0)) || { printf 'Run the uninstaller as your desktop user.\n' >&2; exit 1; }

removed_plugin=${1:-}
source_tree=''
vm_choice=${3:-}
if [[ $removed_plugin == --from-tree ]]; then
  source_tree=${2:?expected the installation tree}
  removed_plugin=''
fi
[[ -z $removed_plugin || ! -e $removed_plugin/manifest.json ]] || exit 0

data_home=${XDG_DATA_HOME:-$HOME/.local/share}
config_home=${XDG_CONFIG_HOME:-$HOME/.config}
state_dir="${OMARCHY_TOOL_STATE_DIR:-$data_home/omarchy-tool}"
config_dir="${OMARCHY_TOOL_CONFIG_DIR:-$config_home/omarchy-tool}"
desktop="${OMARCHY_TOOL_APPLICATIONS_DIR:-$data_home/applications}/windows-vm.desktop"
app_desktop="${OMARCHY_TOOL_APPLICATIONS_DIR:-$data_home/applications}/omarchy-tool.desktop"
vm_desktop="${app_desktop%/*}/omarchy-tool-windows.desktop"
menu="${OMARCHY_TOOL_MENU_FILE:-$config_home/omarchy/extensions/omarchy-menu.jsonc}"
shell_json="${OMARCHY_TOOL_SHELL_JSON:-$config_home/omarchy/shell.json}"
helper_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
source "$helper_dir/i18n.sh"
# shellcheck source=/dev/null
source "$helper_dir/privileged.sh"
# shellcheck source=/dev/null
source "$helper_dir/system-trust.sh"
# shellcheck source=/dev/null
source "$helper_dir/system-helpers.sh"
# shellcheck source=/dev/null
source "$helper_dir/shell-integration.sh"
# shellcheck source=/dev/null
source "$helper_dir/windows-vm-paths.sh"
windows_vm_paths

runtime=$(tool_lock_dir "$state_dir") || exit 1
exec 8>"$runtime/omarchy-tool.lock"
flock 8 || exit 1
# A plugin may have been reinstalled while we waited for an action to finish.
[[ -z $removed_plugin || ! -e $removed_plugin/manifest.json ]] || exit 0

plugin_id=io.github.gsus67.omarchy-tool
removed_id=$plugin_id
if [[ -n $removed_plugin && $(basename -- "$removed_plugin") == omarchy-tool ]]; then
  removed_id=omarchy-tool
fi
package_dir=${OMARCHY_TOOL_PACKAGE_DIR:-/usr/share/omarchy-tool}
if [[ -f $package_dir/manifest.json ]]; then
  package_dir=$(realpath -- "$package_dir") || exit 1
fi
plugin_locations=("${OMARCHY_TOOL_PLUGINS_DIR:-$config_home/omarchy/plugins}")
if [[ -z ${OMARCHY_TOOL_PLUGINS_DIR:-} && $config_home != "$HOME/.config" ]]; then
  plugin_locations+=("$HOME/.config/omarchy/plugins")
fi
remaining_plugin=''
remaining_id=''
for plugins in "${plugin_locations[@]}"; do
  for id in "$plugin_id" omarchy-tool; do
    candidate="$plugins/$id"
    [[ -f $candidate/manifest.json ]] || continue
    candidate=$(realpath -- "$candidate") || continue
    [[ $candidate != "$source_tree" && $candidate != "$removed_plugin" ]] || continue
    [[ $(jq -r '.id // empty' "$candidate/manifest.json") == "$id" ]] || continue
    remaining_plugin=$candidate
    remaining_id=$id
    break 2
  done
done

if [[ -n $remaining_plugin && -z $source_tree && -z $removed_plugin ]]; then
  # Manual invocation of the cached uninstaller has no source installation.
  exit 0
fi
if [[ -n $remaining_plugin || ( -f $package_dir/manifest.json && $package_dir != "$source_tree" ) ]]; then
  if [[ -n $removed_plugin && $remaining_id != "$removed_id" ]]; then
    shell_app_entry "$shell_json" remove "$removed_id" || exit 1
  fi
  survivor=${remaining_plugin:-$package_dir}
  if [[ -x $survivor/bin/omarchy-tool-app ]]; then
    "$survivor/bin/omarchy-tool" integrations 8>&- || exit 1
  fi
  exit 0
fi

# Keep the user's state intact on cancellation or the first system failure.
sys=$(system_directory) || exit 1
webhid_rules="${OMARCHY_TOOL_UDEV_RULES:-/etc/udev/rules.d/70-omarchy-tool-webhid.rules}"
exe_bin="${OMARCHY_TOOL_EXE_BIN_DIR:-/usr/local/bin}/omarchy-tool-exe-thumbnailer"
flags=()
own_vm=false
if [[ -r $WINDOWS_VM_DIR/owner && $(<"$WINDOWS_VM_DIR/owner") == "$EUID" ]]; then
  own_vm=true
  if windows_vm_exists "$WINDOWS_VM_COMPOSE" || [[ -d $WINDOWS_VM_DIR/storage && -e $sys ]]; then
    if [[ -z $vm_choice && -t 0 ]]; then
      printf '%s [y/N] ' "$(tool_text '¿Borrar el disco de la VM? Se conservará la carpeta compartida.')" >&2
      read -r answer || exit 1
      case $answer in y|Y|s|S) vm_choice=--delete-vm-data ;; esac
    fi
    case $vm_choice in
      --delete-vm-data) flags+=(--vm-delete-data) ;;
      *) flags+=(--vm-keep-data) ;;
    esac
  fi
fi
if [[ $own_vm == true || -f $state_dir/windows-vm.secret-stored ]] && ! windows_vm_keyring_lock "$runtime"; then
  printf '%s\n' "$(tool_text 'Espera a que termine la operación con el llavero de Windows.')" >&2
  exit 1
fi
if system_package_owned "$state_dir/exe-icons.icoutils-installed"; then flags+=(--owned-icoutils); fi
if system_package_owned "$state_dir/exe-proton/umu-installed"; then flags+=(--owned-umu); fi
if [[ -e $sys || -L $sys || -f $state_dir/compose.applied || -f $state_dir/windows-disks.applied ||
      -e $webhid_rules || -e $exe_bin || -L $exe_bin || ${#flags[@]} != 0 ]]; then
  system_run uninstall "${flags[@]}" || exit "$?"
  rm -f -- "$state_dir/compose.applied" "$state_dir/windows-disks.applied" \
    "$state_dir/exe-icons.icoutils-installed" "$state_dir/exe-proton/umu-installed" || exit 1
fi

if [[ $own_vm == true || -f $vm_desktop ]]; then
  own_vm=true
  windows_vm_clear_certificate || exit 1
fi
if [[ $own_vm == true || -f $state_dir/windows-vm.secret-stored ]]; then
  if ! windows_vm_clear_secret "$state_dir"; then
    printf '%s\n' "$(tool_text 'Desbloquea el llavero y vuelve a desinstalar para borrar la contraseña.')" >&2
    exit 1
  fi
fi
rm -f -- "$vm_desktop" "$(windows_vm_icon_path)" || exit 1

# The cached Proton cleanup may predate the protected helpers. Remove its
# ownership marker before invoking its user-session cleanup.
rm -f -- "${OMARCHY_TOOL_THUMBNAILERS_DIR:-$data_home/thumbnailers}/omarchy-tool-exe.thumbnailer"
if [[ -d $state_dir/exe-proton ]]; then
  rm -f -- "$state_dir/exe-proton/umu-installed" || exit 1
  # Setup copies cleanup.sh before changing MIME defaults or queuing GE-Proton.
  if [[ -f $state_dir/exe-proton/cleanup.sh || -e $state_dir/exe-proton/defaults.json ||
        -e $state_dir/exe-proton/queued || -e $state_dir/exe-proton/downloaded ]]; then
    bash "$state_dir/exe-proton/cleanup.sh" || exit 1
  fi
fi

# The extension and bookmark are user-owned; keep the ledger on any failure.
if [[ -f $state_dir/disk-tiles/manage.py ]]; then
  python3 "$state_dir/disk-tiles/manage.py" disable "$state_dir/disk-tiles" || exit 1
fi

# ~/Windows/Omarchy Tool: keep only Discos › "Quitar discos" while Windows still
# has letters from "Activar discos" (it deletes itself once run); drop the rest.
# Keep the complete standalone share, including after its VM owner is gone.
windows_share=$(windows_shared_path "$OMARCHY_COMPOSE")
if [[ $own_vm == false ]] &&
   windows_target=$(realpath -m -- "$windows_share") &&
   [[ $windows_target != "$WINDOWS_VM_DIR" && $windows_target != "$WINDOWS_VM_DIR/"* ]]; then
  windows_root="$windows_target/Omarchy Tool"
  for windows_folder in "$windows_root/Discos" "$windows_root"; do
    [[ -d $windows_folder ]] || continue
    rm -f -- "$windows_folder/.plugin-activo" "$windows_folder/Activar discos.cmd" "$windows_folder/discos.txt"
    [[ -e $windows_folder/.letras-puestas ]] || rm -f -- "$windows_folder/omarchy-tool.ps1" "$windows_folder/Quitar discos.cmd"
  done
  rm -rf -- "$windows_root/Periféricos"
  rm -f -- "$windows_root/Devolver periféricos a Linux.cmd" "$windows_root/.devolver-usb"
  rmdir -- "$windows_root/Discos" "$windows_root" 2>/dev/null || true
fi

# Older versions pointed the Windows app at our own launcher; hand it back.
if [[ -f $desktop ]] && grep '^Exec=' "$desktop" | grep -qF -- "$state_dir/windows-vm-launch"; then
  restore="uwsm app -- omarchy-windows-vm launch"
  [[ -s $state_dir/windows-vm.exec ]] && restore=$(head -n1 "$state_dir/windows-vm.exec")
  tmp=$(mktemp "$desktop.XXXXXX") &&
    awk -v exec_line="Exec=$restore" '!done && /^Exec=/ { print exec_line; done = 1; next } { print }' "$desktop" >"$tmp" &&
    { chmod --reference="$desktop" -- "$tmp" 2>/dev/null || true; } &&
    mv -f -- "$tmp" "$desktop"
fi

# Keyboard shortcuts: our Lua file and the guarded line that loads it.
hypr_dir="${OMARCHY_TOOL_HYPR_DIR:-$config_home/hypr}"
rm -f -- "$hypr_dir/omarchy-tool.lua"
mark="-- Added by omarchy-tool: keyboard shortcuts of its features, loaded only while they exist."
if [[ -f $hypr_dir/hyprland.lua ]] && grep -qF -- "$mark" "$hypr_dir/hyprland.lua"; then
  tmp=$(mktemp "$hypr_dir/hyprland.lua.XXXXXX") &&
    awk -v mark="$mark" '
      $0 == mark { skip = 1; next }
      skip && /omarchy-tool\.lua/ { skip = 0; next }
      { skip = 0; lines[++n] = $0 }
      END {
        while (n > 0 && lines[n] == "") n--
        for (i = 1; i <= n; i++) print lines[i]
      }
    ' "$hypr_dir/hyprland.lua" >"$tmp" &&
    mv -f -- "$tmp" "$hypr_dir/hyprland.lua"
  [[ -z ${OMARCHY_TOOL_HYPR_DIR:-} ]] && hyprctl reload >/dev/null 2>&1 || true
fi

# Our Omarchy menu row (written by `omarchy-tool apply`, tagged by its id).
if [[ -f $menu ]]; then
  sed -i '/^  "omarchy-tool": {.*omarchy-shell omarchy-tool toggle/d' "$menu"
  # Setup › Network › IP and per-adapter DNS rows; the network keeps its settings.
  sed -i -E '/^  "setup\.network\.(ip|dns)[.A-Za-z0-9_-]*": \{.*\/network-ip\.sh/d' "$menu"
fi

# The application entry and any pre-app service/widget references.
rm -f -- "$app_desktop"
shell_app_entry "$shell_json" remove "$plugin_id" || exit 1
shell_app_entry "$shell_json" remove omarchy-tool || exit 1

rm -rf -- "$state_dir" "$config_dir"
