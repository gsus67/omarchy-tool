# shellcheck shell=bash
# Standalone Windows 11 setup and session actions on Arch.
windows_vm_available() {
  ! platform_omarchy && [[ $(uname -m) == x86_64 ]]
}

windows_vm_owned() {
  [[ -r $WINDOWS_VM_DIR/owner && $(<"$WINDOWS_VM_DIR/owner") == "$EUID" ]]
}

windows_vm_installed() {
  [[ $COMPOSE_FILE == "$WINDOWS_VM_COMPOSE" && -f $COMPOSE_FILE ]] && windows_vm_owned
}

windows_vm_container_running() {
  local net=/sys/class/net endpoint
  if [[ -v OMARCHY_TOOL_PRIV ]]; then net=${OMARCHY_TOOL_VM_NET:-$net}; fi
  # Compose gives omarchy-windows a dedicated bridge. Its container endpoint
  # is attached during startup, before Dockur downloads Windows or starts QEMU.
  for endpoint in "$net/ot-windows/brif/"*; do
    [[ -L $endpoint && -e $endpoint ]] && return 0
  done
  return 1
}

windows_vm_status() {
  local installed=false running=false ready=false kvm=false keyring=false conflict=false retained=false has_storage=false
  local rdp_client=false ram cores free path=$WINDOWS_VM_DIR summary='Sin instalar' device=/dev/kvm
  if windows_vm_available; then
    command -v xfreerdp3 >/dev/null && rdp_client=true
    windows_vm_exists "$OMARCHY_COMPOSE" && conflict=true
    if windows_vm_exists "$WINDOWS_VM_DIR/owner" && ! windows_vm_owned; then conflict=true; fi
    if windows_vm_owned && [[ -d $WINDOWS_VM_DIR/storage ]]; then
      has_storage=true
      if windows_vm_disk_retained; then retained=true; fi
    fi
    if windows_vm_installed; then
      installed=true
      summary='Instalada'
      if windows_vm_container_running; then
        running=true
        summary='En marcha'
        if timeout 0.5 python3 -I "$TOOL_DIR/bin/windows-vm-rdp-ready.py" 2>/dev/null; then ready=true; fi
      fi
    fi
    if [[ -v OMARCHY_TOOL_PRIV && -n ${OMARCHY_TOOL_VM_KVM:-} ]]; then
      device=$OMARCHY_TOOL_VM_KVM
      [[ -f $device ]] && kvm=true
    fi
    [[ -c $device ]] && kvm=true
    if command -v secret-tool >/dev/null && command -v busctl >/dev/null; then
      timeout 1 busctl --user --quiet status org.freedesktop.secrets >/dev/null 2>&1 && keyring=true
    fi
  fi
  ram=$(awk '/^MemTotal:/ { print int($2 / 1048576 + 0.5); exit }' /proc/meminfo)
  cores=$(nproc)
  while [[ ! -d $path ]]; do path=${path%/*}; path=${path:-/}; done
  free=$(df -B1 --output=avail -- "$path" | awk 'NR == 2 { print int($1 / 1073741824) }')
  jq -n --arg summary "$summary" --argjson installed "$installed" --argjson running "$running" \
    --argjson ready "$ready" --argjson rdpClient "$rdp_client" --argjson kvm "$kvm" --argjson keyring "$keyring" --argjson conflict "$conflict" \
    --argjson retained "$retained" --argjson hasStorage "$has_storage" \
    --argjson ram "$ram" --argjson cores "$cores" --argjson free "${free:-0}" '
      {enabled: $installed, installed: $installed, running: $running, rdpReady: $ready, rdpClient: $rdpClient, kvm: $kvm,
       keyring: $keyring, conflict: $conflict, retained: $retained, hasStorage: $hasStorage,
       ram: $ram, cores: $cores, freeGiB: $free, summary: $summary}'
}

windows_vm_priv() {
  system_feed windows-vm "$@" </dev/null
}

windows_vm_desktop() (
  local launcher="$TOOL_DIR/bin/omarchy-tool" scratch
  launcher=${launcher//\\/\\\\}
  launcher=${launcher//\"/\\\"}
  launcher=${launcher//\`/\\\`}
  launcher=${launcher//\$/\\\$}
  launcher=${launcher//%/%%}
  mkdir -p -- "$APPLICATIONS_DIR"
  scratch=$(mktemp -d -- "$APPLICATIONS_DIR/.windows-vm.XXXXXX")
  trap 'rm -rf -- "$scratch"' EXIT
  {
    printf '%s\n' '[Desktop Entry]' 'Name=Windows VM' 'Name[es]=Máquina virtual de Windows'
    printf 'Exec="%s" windows-vm launch\n' "$launcher"
    printf '%s\n' 'Icon=computer' 'Terminal=false' 'Type=Application' 'Categories=System;Utility;'
  } >"$scratch/entry"
  chmod 644 "$scratch/entry"
  mv -fT -- "$scratch/entry" "$APPLICATIONS_DIR/omarchy-tool-windows.desktop"
)

windows_vm_prepare_share() {
  local shared
  shared=$(windows_shared_path "$WINDOWS_VM_COMPOSE")
  [[ -d $shared && ! -L $shared && -O $shared ]] || fail 'Permisos inseguros en los archivos de la VM.'
  chmod 00700 -- "$shared"
  if ! windows_vm_exists "$HOME/Windows"; then
    ln -sT -- "$shared" "$HOME/Windows" || windows_vm_exists "$HOME/Windows"
  fi
}

windows_vm_install() {
  if (($# != 3)) || [[ ! $1 =~ ^[1-9][0-9]{0,2}$ || ! $2 =~ ^[1-9][0-9]{0,2}$ || ! $3 =~ ^[1-9][0-9]{1,3}$ ]] ||
     (($1 < 4 || $3 < 64)); then
    fail 'Indica RAM, núcleos y tamaño de disco válidos.'
  fi
  if windows_vm_exists "$OMARCHY_COMPOSE"; then fail 'Ya existe una instalación de Omarchy. Usa su gestor de Windows.'; fi
  if windows_vm_exists "$WINDOWS_VM_COMPOSE"; then fail 'La VM de Windows ya está instalada.'; fi
  install_uninstaller
  system_run windows-vm prepare || fail 'No se pudo preparar la VM de Windows.'
  windows_vm_clear_certificate || return
  system_feed windows-vm write-compose <<<"$1 $2 $3" ||
    fail 'No se pudo configurar la VM de Windows.'
  # Resolve again now that the Compose file exists.
  COMPOSE_FILE=$WINDOWS_VM_COMPOSE
  WINDOWS_DISKS_SHARED=$(windows_shared_path "$COMPOSE_FILE")
  USB_WINDOWS_SHARED=$WINDOWS_DISKS_SHARED
  # Used by usb_windows_sync_windows_folder in the USB module.
  # shellcheck disable=SC2034
  USB_WINDOWS_FOLDER="$USB_WINDOWS_SHARED/Omarchy Tool/Periféricos"
  windows_vm_prepare_share
  windows_vm_desktop
  windows_disks_sync_windows_folder
  usb_windows_sync_windows_folder
  compose_sync || fail 'no se pudo cambiar la configuración de Windows'
  windows_vm_priv up || fail 'no se pudo abrir Windows'
}

windows_vm_require() {
  windows_vm_installed || fail 'Windows no está instalado'
}

windows_vm_console() {
  windows_vm_require
  windows_vm_priv firewall || fail 'no se pudo abrir Windows'
  windows_vm_open_console
}

windows_vm_open_console() {
  # GIO reports launch errors and returns once it has handed the URL off.
  gio open 'http://127.0.0.1:8006/?resize=scale' </dev/null >/dev/null 2>&1 8>&- ||
    fail 'No se pudo abrir la consola en http://127.0.0.1:8006/. Instala Chromium o configura un navegador predeterminado.'
}

windows_vm_launch() {
  local no_viewer=false
  while (($#)); do
    case $1 in
      --keep-alive) ;;
      --no-rdp) no_viewer=true ;;
      *) fail 'Opción de VM de Windows inválida.' ;;
    esac
    shift
  done
  windows_vm_require
  windows_vm_prepare_share
  windows_vm_desktop
  if windows_vm_container_running && [[ -z $(windows_disks_applied_problem) ]]; then
    windows_vm_priv firewall || fail 'no se pudo abrir Windows'
  else
    compose_sync || fail 'no se pudo cambiar la configuración de Windows'
    windows_vm_priv up || fail 'no se pudo abrir Windows'
  fi
  if [[ $no_viewer == false ]]; then windows_vm_open_console; fi
}

windows_vm_stop() {
  windows_vm_require
  windows_vm_priv down || fail 'no se pudo apagar Windows'
}

windows_vm_install_id() {
  local stamp="$WINDOWS_VM_DIR/install-id" id
  windows_vm_installed || return 1
  if windows_vm_exists "$stamp"; then
    [[ -f $stamp ]] && system_trusted "$stamp" || return 1
    IFS= read -r id <"$stamp" && [[ -n $id ]] || return 1
    printf '%s\n' "$id"
  else
    # Older installations keep their owner file across Compose edits.
    stat -c 'legacy:%d:%i' -- "$WINDOWS_VM_DIR/owner"
  fi
}

windows_vm_rdp_relock() {
  command -v secret-tool >/dev/null || return
  exec 8>"$1/omarchy-tool.lock"
  flock 8 && [[ $(windows_vm_install_id) == "$2" ]]
}

windows_vm_rdp() {
  set +x
  set +a
  ulimit -c 0
  local user=${1:-} option=${2:-} marker="$STATE_DIR/windows-vm.secret-stored"
  local vm_password from_keyring=false install_id lock rdp_status=0
  export -n vm_password
  ((1 <= $# && $# <= 2)) && [[ -n $user && ${#user} -le 64 && $user != *[[:cntrl:]]* ]] &&
    [[ -z $option || $option == --stdin ]] || fail 'Indica un usuario de Windows válido.'
  windows_vm_require
  [[ -n $(usb_windows_vm_pid) ]] || fail 'Inicia Windows antes de conectar por RDP.'
  command -v xfreerdp3 >/dev/null || fail 'Instala FreeRDP para usar el escritorio remoto.'
  vm_password=''
  if [[ $option == --stdin ]]; then
    IFS= read -r -n 1025 -t 30 vm_password || fail 'Introduce la contraseña de Windows.'
  elif command -v secret-tool >/dev/null; then
    vm_password=$(timeout 5 secret-tool lookup -- service omarchy-tool-windows account "$user" 2>/dev/null) || vm_password=''
    if [[ -n $vm_password ]]; then from_keyring=true; fi
  fi
  if [[ -z $vm_password && -t 0 ]]; then
    printf '%s ' "$(tool_text 'Introduce la contraseña de Windows.')" >&2
    IFS= read -rs -n 1025 vm_password || true
    printf '\n' >&2
  fi
  [[ -n $vm_password && ${#vm_password} -le 1024 && $vm_password != *[[:cntrl:]]* ]] ||
    fail 'Introduce la contraseña de Windows.'
  install_id=$(windows_vm_install_id) || return
  lock=$(tool_lock_dir "$STATE_DIR") || return
  # The desktop session can run indefinitely. Release the mutation lock.
  exec 8>&-
  # FreeRDP 3 can fail at startup if WLOG_FILTER is set, even to an empty value.
  printf '%s\n' "/u:$user" "/p:$vm_password" /v:127.0.0.1:3389 /cert:tofu /sec:nla \
    /dynamic-resolution /clipboard | env -u WLOG_FILTER WLOG_APPENDER=CONSOLE WLOG_LEVEL=OFF \
    xfreerdp3 /args-from:stdin >/dev/null 2>&1 || rdp_status=$?
  # FreeRDP reports logoffs and other session endings as protocol exit codes.
  # Status 1 also occurs on local startup failure, so require another status.
  # Recheck the install after locking, since removal may finish during RDP.
  case $rdp_status in
    0|2|3|5|11|12)
      if [[ $from_keyring == false ]] && windows_vm_rdp_relock "$lock" "$install_id"; then
        if printf '%s' "$vm_password" | timeout 5 secret-tool store --label='Omarchy Tool Windows VM' -- \
          service omarchy-tool-windows account "$user" >/dev/null 2>&1; then
          mkdir -p -- "$STATE_DIR"
          (umask 077; : >"$marker")
        fi
      fi ;;
    132|134|154)
      if [[ $from_keyring == true ]] && windows_vm_rdp_relock "$lock" "$install_id" &&
         [[ $(timeout 5 secret-tool lookup -- service omarchy-tool-windows account "$user" 2>/dev/null) == "$vm_password" ]]; then
        timeout 5 secret-tool clear -- service omarchy-tool-windows account "$user" >/dev/null 2>&1 || :
      fi
      fail 'Windows rechazó las credenciales de RDP. Comprueba el usuario y la contraseña.' ;;
    *) fail 'No se pudo conectar por RDP. Comprueba que Escritorio remoto esté activo en Windows.' ;;
  esac
}

windows_vm_remove() {
  local option=${1:-} desktop="$APPLICATIONS_DIR/omarchy-tool-windows.desktop"
  if (($# == 0)) && [[ -t 0 ]]; then
    printf '%s [y/N] ' "$(tool_text '¿Borrar el disco de la VM? Responde no para desinstalar conservando el disco.')" >&2
    IFS= read -r option || fail 'Desinstalación de la VM cancelada.'
    case $option in
      y|Y|s|S) option=--delete-data ;;
      ''|n|N) option=--keep-data ;;
      *) fail 'Desinstalación de la VM cancelada.' ;;
    esac
  else
    (($# == 1)) && [[ $option == --keep-data || $option == --delete-data ]] ||
      fail 'Confirma si quieres borrar el disco de la VM.'
  fi
  if windows_vm_owned; then
    windows_vm_priv remove "$option" || fail 'No se pudo desinstalar la VM de Windows.'
  elif windows_vm_exists "$WINDOWS_VM_DIR/owner" || windows_vm_exists "$WINDOWS_VM_COMPOSE" ||
       [[ ! -f $desktop && ! -f $STATE_DIR/windows-vm.secret-stored ]]; then
    fail 'Windows no está instalado'
  fi
  if [[ $option == --delete-data ]]; then windows_vm_clear_certificate || return; fi
  windows_vm_clear_secret "$STATE_DIR" || fail 'Desbloquea el llavero y vuelve a desinstalar para borrar la contraseña.'
  rm -f -- "$desktop" "$STATE_DIR/compose.applied" "$STATE_DIR/usb-live.state"
}

windows_vm_packages_remove() {
  [[ $# == 1 && $1 == --owned ]] || fail 'Opción de VM de Windows inválida.'
  windows_vm_priv packages-remove --owned || fail 'No se pudieron quitar los paquetes de la VM.'
}
