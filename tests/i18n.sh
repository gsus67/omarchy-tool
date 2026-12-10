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
# Never the host's thumbnailer: with it installed, status asks for icoutils.
export OMARCHY_TOOL_EXE_BIN_DIR="$work/exe-bin"
# No SSH server here, so status never asks the real systemctl or firewall.
export OMARCHY_TOOL_SSHD="$work/no-sshd" OMARCHY_TOOL_SSH_STATE="$work/ssh-port-state"
printf '%s\n' 'PRETTY_NAME="Arch Linux"' 'ID=arch' >"$work/os-release"
export OMARCHY_TOOL_OS_RELEASE="$work/os-release"
printf '{}\n' > "$OMARCHY_TOOL_COMPOSE"
jq -n --arg path "$HOME" '{modules:{"windows-disks":{enabled:true,disks:[{path:$path,name:"Mi disco",letter:"X"}]},"usb-windows":{enabled:true,devices:[]},"web-devices":{enabled:true,devices:[{id:"093a:822a",name:"Ratón mío"}]},"exe-icons":{enabled:true},"exe-proton":{enabled:true}}}' > "$work/config/config.json"

english=$(LC_ALL=C.UTF-8 LC_MESSAGES=es_ES.UTF-8 "$repo/bin/gfa-tool" status)
jq -e '.language=="en" and .modules["windows-disks"].summary=="Sharing 1 disk" and .modules["usb-windows"].summary=="0 in Windows" and .modules["web-devices"].summary=="1 with access" and .modules["exe-icons"].summary=="Enabled" and .modules["exe-proton"].summary=="Enabled"' <<< "$english" >/dev/null
jq -e '.modules["windows-disks"].disks[0].name=="Mi disco" and .modules["web-devices"].devices[0].name=="Ratón mío"' <<< "$english" >/dev/null
echo 'ok - LC_ALL takes precedence; all summaries are English; user names are unchanged'

spanish=$(env -u LC_ALL -u LC_MESSAGES LANG=es_MX.UTF-8 "$repo/bin/gfa-tool" status)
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
jq -e '.en | .["Máquina virtual de Windows"] == "Windows VM" and .["VM de Windows"] == "Windows VM" and .Instalar == "Install" and
  .Desinstalar == "Uninstall" and .["Añadir"] == "Add" and .Quitar == "Remove"' "$repo/i18n/messages.json" >/dev/null
echo 'ok - Windows VM and button labels are localized'
jq -e '.en | .Sistema == "System" and
  (.["Pulsa Aplicar para elegir esta carpeta. Hace falta para activar la copia automática en la pestaña Sistema."] | contains("in the System tab")) and
  (keys | map(select(test("pestaña Omarchy"))) == [])' "$repo/i18n/messages.json" >/dev/null
echo 'ok - the main tab is called System'
jq -e '.en | .["Windows se está iniciando o Escritorio remoto aún no está activado."] == "Windows is starting or Remote Desktop is still disabled." and
  .["Escribe el usuario de Windows."] == "Enter the Windows username." and
  .["Sin llavero disponible, escribe la contraseña para cada conexión."] == "With no keyring available, enter the password each time you connect." and
  .["No se pudo guardar la contraseña de Escritorio remoto en el llavero."] == "Could not save the Remote Desktop password in the keyring." and
  .["Ya hay una sesión de Escritorio remoto abierta."] == "A Remote Desktop session is already open." and
  .["Abrir Windows"] == "Open Windows" and
  .["Cuando termine la instalación de Windows, usa una vez el botón Conectar por RDP de GFA Tool."] == "After Windows Setup finishes, click Connect via RDP in GFA Tool once." and
  .["GFA Tool actualizado"] == "GFA Tool updated" and
  (keys | map(select(test("Omarchy Tool actualizado|RDP de Omarchy Tool|ajeno a Omarchy Tool"))) == []) and
  .["Iniciar y abrir consola"] == "Start and open console" and
  (.["Otra conexión de Escritorio remoto tomó el control. Windows sigue encendido."] | contains("Windows is still running.")) and
  (.["No se apagó Windows automáticamente. Consola: http://127.0.0.1:8006/."] | contains("http://127.0.0.1:8006/")) and
  .["Espera a que termine la operación en curso."] == "Wait for the current operation to finish." and
  (.["En el instalador elige Windows Pro, Education o Enterprise para usar Escritorio remoto. Windows Home carece de servidor RDP."] | contains("Windows Home")) and
  (.["No se pudo abrir la consola en http://127.0.0.1:8006/. Instala Chromium o configura un navegador predeterminado."] | contains("Install Chromium"))' "$repo/i18n/messages.json" >/dev/null
echo 'ok - Windows setup, console and RDP guidance is localized'
# shellcheck disable=SC2016 # The child shell expands its own arguments.
env -u LC_ALL LC_MESSAGES=es bash -c 'source "$1/bin/i18n.sh"; [[ $(tool_text "Keeping %1 because another package depends on it." icoutils) == "Se conserva icoutils porque otro paquete depende de él." ]]' _ "$repo"
echo 'ok - package retention warning is translated'
printf '%s\n' 'PRETTY_NAME="Example OS"' 'ID=example' >"$work/os-release-unknown"
[[ $(LC_ALL=C.UTF-8 OMARCHY_TOOL_OS_RELEASE="$work/os-release-unknown" "$repo/bin/gfa-tool" help | sed -n 2p) == 'Unsupported distribution. Features that install packages are turned off.' ]]
[[ $(env -u LC_ALL -u LC_MESSAGES LANG=es_MX.UTF-8 OMARCHY_TOOL_OS_RELEASE="$work/os-release-unknown" "$repo/bin/gfa-tool" help | sed -n 2p) == 'Distribución no compatible. Las funciones que instalan paquetes están desactivadas.' ]]
echo 'ok - the unsupported distribution warning is translated'
jq -e '.en["Los repositorios habilitados de %1 no tienen el paquete %2. Revisa los repositorios y vuelve a intentarlo."] == "The enabled %1 repositories do not have the package %2. Check your repositories and try again."' "$repo/i18n/messages.json" >/dev/null
echo 'ok - the missing repository package error is translated'

mkdir -p "$work/prefix/drive_c/users/steamuser/Saved Games/Mi Juego"
printf x >"$work/prefix/drive_c/users/steamuser/Saved Games/Mi Juego/slot"
export WINEPREFIX="$work/prefix" OMARCHY_TOOL_PROTON_SAVES_DIR="$work/copies" OMARCHY_TOOL_WINESERVER_PID=4242
[[ $(LC_ALL=C.UTF-8 "$repo/bin/gfa-tool" exe-proton saves-save 2>&1 >/dev/null) == "gfa-tool: close Proton before saving or loading" ]]
[[ $(env -u LC_ALL -u LC_MESSAGES LANG=es_MX.UTF-8 "$repo/bin/gfa-tool" exe-proton saves-save 2>&1 >/dev/null) == "gfa-tool: cierra Proton antes de guardar o cargar" ]]
[[ $(LC_ALL=C.UTF-8 "$repo/bin/gfa-tool" exe-proton saves-list | jq -r '.groups[0].name') == "Mi Juego" ]]
echo 'ok - save errors are translated; user folder names are unchanged'

mkdir -p "$work/disk-tiles-bin" "$work/state/disk-tiles"
printf '#!/bin/bash\nexit 0\n' >"$work/disk-tiles-bin/notify-send"
chmod 700 "$work/disk-tiles-bin/notify-send"
export PATH="$work/disk-tiles-bin:$PATH"
disk_tiles_error() {
  local output
  if output=$("$@" XDG_DATA_HOME=relative "$repo/bin/gfa-tool" disk-tiles enable 2>&1); then
    return 1
  fi
  printf '%s\n' "$output"
}
[[ $(disk_tiles_error env LC_ALL=C.UTF-8 LC_MESSAGES=es) == $'Disk tiles: XDG paths must be absolute\ngfa-tool: could not enable Disk tiles' ]]
[[ $(disk_tiles_error env -u LC_ALL -u LC_MESSAGES LANG=es_MX.UTF-8) == $'Discos en mosaicos: Las rutas XDG deben ser absolutas\ngfa-tool: no se pudo activar Discos en mosaicos' ]]
cp "$repo/bin/disk-tiles.py" "$work/state/disk-tiles/manage.py"
cp "$repo/i18n/messages.json" "$work/state/messages.json"
if cached_error=$(env -u LC_ALL -u LC_MESSAGES LANG=es_MX.UTF-8 XDG_DATA_HOME=relative \
  python3 "$work/state/disk-tiles/manage.py" probe "$work/state/disk-tiles" 2>&1); then
  exit 1
fi
[[ $cached_error == 'Discos en mosaicos: Las rutas XDG deben ser absolutas' ]]
echo 'ok - Disk tiles CLI errors and the cached helper use the selected language'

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
[[ $(LC_ALL=C.UTF-8 "$repo/bin/gfa-tool" cleanup cache-mark '["../x"]' on 2>&1) == "gfa-tool: invalid cache folder" ]]
[[ $(env -u LC_ALL -u LC_MESSAGES LANG=es_MX.UTF-8 "$repo/bin/gfa-tool" cleanup cache-mark '["../x"]' on 2>&1) == "gfa-tool: carpeta de caché no válida" ]]
[[ $(LC_ALL=C.UTF-8 "$repo/bin/gfa-tool" cleanup list | jq -r '.categories[0].rows[0].folders[0].name') == "Mi Caché" ]]
echo 'ok - cleanup errors are translated; folder names are unchanged'

while IFS= read -r -d '' page; do
  /usr/lib/qt6/bin/qmlformat "$page" >/dev/null
done < <(find "$repo"/ToolPanel.qml "$repo"/modules "$repo"/app "$repo"/Ui -type f -name '*.qml' -print0)
echo 'ok - translated QML pages parse'
