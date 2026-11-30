#!/bin/bash
# Locale and catalog tests use only temporary state and never change settings.
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d "${OMARCHY_TOOL_TEST_PARENT:-/tmp}/omarchy-tool-i18n.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
# shellcheck source=tests/command-guards.sh
source "$repo/tests/command-guards.sh"
test_guard_init "$work"
trap 'test_guard_cleanup "$?" "$work"' EXIT
export OMARCHY_TOOL_PRIV=false
mkdir -p "$work/config" "$work/state" "$work/runtime" "$work/usb" "$work/hid" "$work/disk"
export HOME="$work/home/user"
umask 022
export OMARCHY_TOOL_SHARE_BASES="${HOME%/*}" OMARCHY_TOOL_TRUSTED_UID="$EUID"
mkdir -p -- "$HOME"

export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share" XDG_STATE_HOME="$HOME/.local/state"
export OMARCHY_TOOL_CONFIG_DIR="$work/config" OMARCHY_TOOL_STATE_DIR="$work/state"
export XDG_RUNTIME_DIR="$work/runtime"
export OMARCHY_TOOL_USB_SYS="$work/usb" OMARCHY_TOOL_HIDRAW_SYS="$work/hid"
export OMARCHY_TOOL_COMPOSE="$work/compose.yml" OMARCHY_TOOL_VM_PID=""
export OMARCHY_TOOL_OMARCHY=/usr/bin/false
printf '{}\n' > "$OMARCHY_TOOL_COMPOSE"
jq -n --arg path "$HOME" '{modules:{"windows-disks":{enabled:true,disks:[{path:$path,name:"Mi disco",letter:"X"}]},"usb-windows":{enabled:true,devices:[]},"web-devices":{enabled:true,devices:[{id:"093a:822a",name:"Ratón mío"}]},"exe-icons":{enabled:true},"exe-proton":{enabled:true}}}' > "$work/config/config.json"

english=$(LC_ALL=C.UTF-8 LC_MESSAGES=es_ES.UTF-8 "$repo/bin/omarchy-tool" status)
jq -e '.language=="en" and .modules["windows-disks"].summary=="Sharing 1 disk" and .modules["usb-windows"].summary=="0 in Windows" and .modules["web-devices"].summary=="1 with access" and .modules["exe-icons"].summary=="Enabled" and .modules["exe-proton"].summary=="Enabled"' <<< "$english" >/dev/null
jq -e '.modules["windows-disks"].disks[0].name=="Mi disco" and .modules["web-devices"].devices[0].name=="Ratón mío"' <<< "$english" >/dev/null
echo 'ok - LC_ALL takes precedence; all summaries are English; user names are unchanged'

spanish=$(env -u LC_ALL -u LC_MESSAGES LANG=es_MX.UTF-8 "$repo/bin/omarchy-tool" status)
jq -e '.language=="es" and .modules["windows-disks"].summary=="Comparte 1 disco" and .modules["usb-windows"].summary=="0 en Windows" and .modules["web-devices"].summary=="1 con acceso" and .modules["exe-icons"].summary=="Activado" and .modules["exe-proton"].summary=="Activado"' <<< "$spanish" >/dev/null
echo 'ok - Spanish regional locales translate all module summaries'

LC_ALL=C.UTF-8 bash -c 'source "$1/bin/i18n.sh"; [[ $(tool_text "no existe la carpeta: %1" "a&b") == "folder does not exist: a&b" ]]' _ "$repo"
env -u LC_ALL LC_MESSAGES=es LANG=en_US.UTF-8 bash -c 'source "$1/bin/i18n.sh"; [[ $(tool_text "unknown command or module: %1" example) == "comando o módulo desconocido: example" ]]' _ "$repo"
echo 'ok - message locale precedence and literal argument interpolation'
LC_ALL=C.UTF-8 bash -c 'source "$1/bin/i18n.sh"; source "$1/bin/share-paths.sh"; [[ $(share_path_message nested /tmp) == "Share a mounted disk or your whole home folder." && $(tool_text "Hay carpetas compartidas inseguras en Windows. Autoriza su retirada cuando se pida tu contraseña.") == "Windows has unsafe shares. Authorize their removal when asked for your password." ]]' _ "$repo"
env -u LC_ALL LC_MESSAGES=es bash -c 'source "$1/bin/i18n.sh"; source "$1/bin/share-paths.sh"; [[ $(share_path_message owner /tmp) == "La ruta compartida tiene propietario o permisos inseguros." ]]' _ "$repo"
echo 'ok - new Windows share diagnostics are translated'
[[ $(jq -r '.modules["windows-vm"].summary' <<<"$english") == 'Not installed' ]]
[[ $(jq -r '.modules["windows-vm"].summary' <<<"$spanish") == 'Sin instalar' ]]
jq -e '.en | .["Máquina virtual de Windows"] == "Windows VM" and .Instalar == "Install" and
  .Desinstalar == "Uninstall" and .["Añadir"] == "Add" and .Quitar == "Remove"' "$repo/i18n/messages.json" >/dev/null
echo 'ok - Windows VM and button labels are localized'
# shellcheck disable=SC2016 # The child shell expands its own arguments.
env -u LC_ALL LC_MESSAGES=es bash -c 'source "$1/bin/i18n.sh"; [[ $(tool_text "Keeping %1 because another package depends on it." icoutils) == "Se conserva icoutils porque otro paquete depende de él." ]]' _ "$repo"
echo 'ok - package retention warning is translated'

mkdir -p "$work/prefix/drive_c/users/steamuser/Saved Games/Mi Juego"
printf x >"$work/prefix/drive_c/users/steamuser/Saved Games/Mi Juego/slot"
export WINEPREFIX="$work/prefix" OMARCHY_TOOL_PROTON_SAVES_DIR="$work/copies" OMARCHY_TOOL_WINESERVER_PID=4242
[[ $(LC_ALL=C.UTF-8 "$repo/bin/omarchy-tool" exe-proton saves-save 2>&1 >/dev/null) == "omarchy-tool: close Proton before saving or loading" ]]
[[ $(env -u LC_ALL -u LC_MESSAGES LANG=es_MX.UTF-8 "$repo/bin/omarchy-tool" exe-proton saves-save 2>&1 >/dev/null) == "omarchy-tool: cierra Proton antes de guardar o cargar" ]]
[[ $(LC_ALL=C.UTF-8 "$repo/bin/omarchy-tool" exe-proton saves-list | jq -r '.groups[0].name') == "Mi Juego" ]]
echo 'ok - save errors are translated; user folder names are unchanged'

mkdir -p "$work/cleanup-temp" "$work/cleanup-cache/Mi Caché" "$work/cleanup-proc/self" "$work/cleanup-core" "$work/cleanup-journal" "$work/cleanup-run" "$work/fake-tools"
: >"$work/cleanup-proc/self/mountinfo"
# Never the host's package tools.
printf '#!/bin/bash\nexit 0\n' >"$work/fake-tools/paccache"
printf '#!/bin/bash\nexit 1\n' >"$work/fake-tools/pacman"
chmod 700 "$work/fake-tools/paccache" "$work/fake-tools/pacman"
export PATH="$work/fake-tools:$PATH"
printf x >"$work/cleanup-cache/Mi Caché/data"
export OMARCHY_TOOL_CLEANUP_TEMP_DIR="$work/cleanup-temp" OMARCHY_TOOL_CLEANUP_CACHE_DIR="$work/cleanup-cache" OMARCHY_TOOL_CLEANUP_PROC_DIR="$work/cleanup-proc"
export OMARCHY_TOOL_CLEANUP_COREDUMP_DIR="$work/cleanup-core" OMARCHY_TOOL_CLEANUP_JOURNAL_DIR="$work/cleanup-journal" OMARCHY_TOOL_CLEANUP_RUNTIME_JOURNAL_DIR="$work/cleanup-run"
[[ $(LC_ALL=C.UTF-8 "$repo/bin/omarchy-tool" cleanup cache-mark '["../x"]' on 2>&1) == "omarchy-tool: invalid cache folder" ]]
[[ $(env -u LC_ALL -u LC_MESSAGES LANG=es_MX.UTF-8 "$repo/bin/omarchy-tool" cleanup cache-mark '["../x"]' on 2>&1) == "omarchy-tool: carpeta de caché no válida" ]]
[[ $(LC_ALL=C.UTF-8 "$repo/bin/omarchy-tool" cleanup list | jq -r '.categories[0].rows[0].folders[0].name') == "Mi Caché" ]]
echo 'ok - cleanup errors are translated; folder names are unchanged'

while IFS= read -r -d '' page; do
  /usr/lib/qt6/bin/qmlformat "$page" >/dev/null
done < <(find "$repo"/ToolPanel.qml "$repo"/modules "$repo"/app "$repo"/Ui -type f -name '*.qml' -print0)
echo 'ok - translated QML pages parse'
