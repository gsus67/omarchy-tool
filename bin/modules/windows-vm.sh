# shellcheck shell=bash
# Standalone Windows 11 setup and session actions on Arch.
WINDOWS_VM_CONSOLE_ERROR='No se pudo abrir la consola en http://127.0.0.1:8006/. Instala Chromium o configura un navegador predeterminado.'

windows_vm_available() {
  ! platform_omarchy && [[ $(uname -m) == x86_64 ]] && distro_supported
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

windows_vm_rdp_ready() {
  timeout 0.5 python3 -I "$TOOL_DIR/bin/windows-vm-rdp-ready.py" 2>/dev/null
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
        if windows_vm_rdp_ready; then ready=true; fi
      fi
    fi
    if [[ -v OMARCHY_TOOL_PRIV && -n ${OMARCHY_TOOL_VM_KVM:-} ]]; then
      device=$OMARCHY_TOOL_VM_KVM
      [[ -f $device ]] && kvm=true
    fi
    [[ -c $device ]] && kvm=true
    if command -v secret-tool >/dev/null && command -v busctl >/dev/null; then
      # The bus lists both acquired and activatable names without starting them.
      if timeout 1 busctl --user --full --no-legend --no-pager list 2>/dev/null |
        awk '$1 == "org.freedesktop.secrets" { found = 1 } END { exit !found }'; then
        keyring=true
      fi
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
  local launcher="$TOOL_DIR/bin/gfa-tool" icon scratch icon_scratch=''
  icon=$(windows_vm_icon_path)
  launcher=${launcher//\\/\\\\}
  launcher=${launcher//\"/\\\"}
  launcher=${launcher//\`/\\\`}
  launcher=${launcher//\$/\\\$}
  launcher=${launcher//%/%%}
  # Exec quoting is interpreted after the Desktop Entry string escapes.
  launcher=${launcher//\\/\\\\}
  launcher=${launcher//$'\n'/\\n}
  launcher=${launcher//$'\r'/\\r}
  launcher=${launcher//$'\t'/\\t}
  mkdir -p -- "$APPLICATIONS_DIR" "${icon%/*}" || return
  scratch=$(mktemp -d -- "$APPLICATIONS_DIR/.windows-vm.XXXXXX") || return
  trap 'rm -rf -- "$scratch"; if [[ -n $icon_scratch ]]; then rm -rf -- "$icon_scratch"; fi' EXIT
  if ! cmp -s -- "$TOOL_DIR/windows/omarchy-tool-windows.svg" "$icon"; then
    icon_scratch=$(mktemp -d -- "${icon%/*}/.omarchy-tool-windows.XXXXXX") || return
    install -m 0644 -- "$TOOL_DIR/windows/omarchy-tool-windows.svg" "$icon_scratch/icon" &&
      mv -fT -- "$icon_scratch/icon" "$icon" || return
  fi
  {
    printf '%s\n' '[Desktop Entry]' 'Name=Windows' 'Name[es]=Windows'
    printf 'Exec="%s" windows-vm launch\n' "$launcher"
    printf '%s\n' 'Icon=omarchy-tool-windows' 'Terminal=false' 'Type=Application' 'Categories=System;'
  } >"$scratch/entry" && chmod 644 "$scratch/entry" &&
    mv -fT -- "$scratch/entry" "$APPLICATIONS_DIR/omarchy-tool-windows.desktop"
)

windows_vm_apply() {
  if windows_vm_available && windows_vm_installed; then windows_vm_desktop; fi
}

windows_vm_prepare_share() {
  local shared
  shared=$(windows_shared_path "$WINDOWS_VM_COMPOSE")
  [[ -d $shared && ! -L $shared && -O $shared ]] || fail 'Permisos inseguros en los archivos de la VM.'
  chmod 00700 -- "$shared" || return
  if ! windows_vm_exists "$HOME/Windows"; then
    ln -sT -- "$shared" "$HOME/Windows" || windows_vm_exists "$HOME/Windows"
  fi
}

windows_vm_install() {
  local lock keyring_fd
  if (($# != 3)) || [[ ! $1 =~ ^[1-9][0-9]{0,2}$ || ! $2 =~ ^[1-9][0-9]{0,2}$ || ! $3 =~ ^[1-9][0-9]{1,3}$ ]] ||
     (($1 < 4 || $3 < 64)); then
    fail 'Indica RAM, núcleos y tamaño de disco válidos.'
  fi
  if windows_vm_exists "$OMARCHY_COMPOSE"; then fail 'Ya existe una instalación de Omarchy. Usa su gestor de Windows.'; fi
  if windows_vm_exists "$WINDOWS_VM_COMPOSE"; then fail 'La VM de Windows ya está instalada.'; fi
  lock=$(tool_lock_dir "$STATE_DIR") || return
  windows_vm_keyring_lock "$lock" || fail 'Espera a que termine la operación con el llavero de Windows.'
  install_uninstaller
  operation_progress 10 'Instalando los paquetes de la VM'
  system_run windows-vm prepare || fail 'No se pudo preparar la VM de Windows.'
  windows_vm_clear_certificate || return
  operation_progress 50 'Configurando la VM de Windows'
  system_feed windows-vm write-compose <<<"$1 $2 $3" ||
    fail 'No se pudo configurar la VM de Windows.'
  # Resolve again now that the Compose file exists.
  COMPOSE_FILE=$WINDOWS_VM_COMPOSE
  WINDOWS_DISKS_SHARED=$(windows_shared_path "$COMPOSE_FILE")
  USB_WINDOWS_SHARED=$WINDOWS_DISKS_SHARED
  # Used by usb_windows_sync_windows_folder in the USB module.
  # shellcheck disable=SC2034
  USB_WINDOWS_FOLDER="$USB_WINDOWS_SHARED/Omarchy Tool/Periféricos"
  windows_vm_prepare_share || fail 'Permisos inseguros en los archivos de la VM.'
  windows_vm_desktop || fail 'No se pudo instalar la entrada de Windows en el menú.'
  windows_disks_sync_windows_folder
  usb_windows_sync_windows_folder
  compose_sync || fail 'no se pudo cambiar la configuración de Windows'
  operation_progress 80 'Arrancando Windows'
  windows_vm_priv up || fail 'no se pudo abrir Windows'
}

windows_vm_require() {
  windows_vm_installed || fail 'Windows no está instalado'
}

windows_vm_console() {
  case "$#:${1:-}" in
    0:) windows_vm_require; windows_vm_priv firewall || fail 'no se pudo abrir Windows' ;;
    1:--start) windows_vm_start ;;
    *) fail 'Opción de VM de Windows inválida.' ;;
  esac
  windows_vm_open_console || fail "$WINDOWS_VM_CONSOLE_ERROR"
}

windows_vm_open_console() {
  # GIO reports launch errors and returns once it has handed the URL off.
  gio open 'http://127.0.0.1:8006/?resize=scale' </dev/null >/dev/null 2>&1 8>&- 9>&-
}

windows_vm_start() {
  local action=up
  windows_vm_require
  windows_vm_prepare_share || fail 'Permisos inseguros en los archivos de la VM.'
  windows_vm_desktop || fail 'No se pudo instalar la entrada de Windows en el menú.'
  if windows_vm_container_running && [[ -z $(windows_disks_applied_problem) ]]; then
    action=firewall
  else
    compose_sync >&2 || windows_vm_start_error 'no se pudo cambiar la configuración de Windows'
  fi
  windows_vm_priv "$action" "$@" || windows_vm_start_error 'no se pudo abrir Windows'
}

windows_vm_start_error() {
  local detail=''
  if [[ -n ${start_dir:-} ]]; then
    detail=$(tail -n 1 -- "$start_dir/stderr" | LC_ALL=C tr -d '[:cntrl:]')
    detail=${detail#gfa-tool: }
    detail=${detail#omarchy-tool: }
  fi
  fail "${detail:-$1}"
}

windows_vm_session_lock() {
  # Keep one lock across graphical sessions and across the menu and panel.
  local runtime lock
  runtime=$(tool_lock_dir "$STATE_DIR") || return
  lock="$runtime/windows-vm-rdp.lock"
  (umask 077; : >>"$lock") || return
  exec 9<"$lock" || return
  flock -n 9 || fail 'Ya hay una sesión de Escritorio remoto abierta.'
}

windows_vm_wait_rdp() {
  # SECONDS has one-second resolution. Allow at least 150 elapsed seconds.
  local deadline=$((SECONDS + 151))
  while ((SECONDS < deadline)); do
    windows_vm_rdp_ready && return 0
    sleep 1
  done
  return 1
}

windows_vm_check_rdp_idle() {
  local peers
  peers=$(ss -Hnt state established '( dst 127.0.0.1 and dport = :3389 )' 8>&- 9>&-) ||
    fail 'No se pudieron comprobar otras conexiones de Escritorio remoto.'
  [[ -z $peers ]] || fail 'Ya hay una sesión de Escritorio remoto abierta.'
}

windows_vm_launch_done() {
  local status=$1 message
  trap - EXIT HUP INT TERM
  if [[ -n ${start_dir:-} ]]; then rm -rf -- "$start_dir"; fi
  ((status != 0)) || return 0
  message=${OPERATION_ERROR:-$(tool_text 'no se pudo abrir Windows')}
  if [[ ${offer_console:-false} == true ]]; then
    message+=$'\n'$(tool_text 'No se apagó Windows automáticamente. Consola: http://127.0.0.1:8006/.')
    if ! windows_vm_open_console; then
      message+=$'\n'$(tool_text "$WINDOWS_VM_CONSOLE_ERROR")
    fi
  fi
  # Notifications can interpret markup in helper diagnostics.
  tool_notify critical Windows "$(jq -nr --arg message "$message" '$message | @html')"
}

windows_vm_rdp_interrupted() {
  windows_vm_cancel_child
  OPERATION_ERROR=$(tool_text 'Se canceló Escritorio remoto. Windows sigue encendido.')
  printf 'gfa-tool: %s\n' "$OPERATION_ERROR" >&2
  exit "$1"
}

windows_vm_setup_console() {
  windows_vm_open_console || fail "$WINDOWS_VM_CONSOLE_ERROR"
  tool_notify normal Windows "$(tool_text 'Cuando termine la instalación de Windows, usa una vez el botón Conectar por RDP de GFA Tool.')"
}

windows_vm_launch() {
  local no_viewer=false keep_alive=false offer_console=false vm_child='' setup_pending=false
  local boot_state user='' install_id vm_run current_run lock start_dir=''
  OPERATION_ERROR=''
  while (($#)); do
    case $1 in
      --keep-alive) keep_alive=true ;;
      --no-rdp) no_viewer=true ;;
      *) fail 'Opción de VM de Windows inválida.' ;;
    esac
    shift
  done
  if [[ $no_viewer == true ]]; then
    windows_vm_start
    return
  fi
  trap 'windows_vm_launch_done "$?"' EXIT
  windows_vm_session_lock || fail 'No se pudo bloquear la sesión de Escritorio remoto.'
  trap 'windows_vm_rdp_interrupted 129' HUP
  trap 'windows_vm_rdp_interrupted 130' INT
  trap 'windows_vm_rdp_interrupted 143' TERM
  start_dir=$(mktemp -d) || fail 'no se pudo abrir Windows'
  if ! boot_state=$(windows_vm_start --boot-state 2>"$start_dir/stderr"); then
    OPERATION_ERROR=$(tail -n 1 -- "$start_dir/stderr")
    OPERATION_ERROR=${OPERATION_ERROR#gfa-tool: }
    OPERATION_ERROR=${OPERATION_ERROR#omarchy-tool: }
    cat -- "$start_dir/stderr" >&2
    exit 1
  fi
  cat -- "$start_dir/stderr" >&2
  rm -rf -- "$start_dir"
  start_dir=''
  if [[ $boot_state != windows-booted ]]; then
    if ! install_id=$(windows_vm_install_id) ||
       ! user=$(windows_vm_saved_account "$install_id" true) ||
       ! windows_vm_rdp_ready; then
      windows_vm_setup_console
      return
    fi
    setup_pending=true
  else
    install_id=$(windows_vm_install_id) || fail 'Windows no está instalado'
  fi
  offer_console=true
  command -v xfreerdp3 >/dev/null || fail 'Instala FreeRDP para usar el escritorio remoto.'
  lock=$(tool_lock_dir "$STATE_DIR") || return
  exec 8>&-
  if [[ $boot_state == windows-booted ]]; then
    user=$(windows_vm_saved_account "$install_id") || fail 'Guarda tus credenciales de Windows conectándote desde GFA Tool.'
    windows_vm_wait_rdp || fail 'Se agotó el tiempo de espera de Escritorio remoto.'
  fi
  windows_vm_rdp_relock "$lock" "$install_id" || fail 'La VM de Windows cambió durante el lanzamiento.'
  vm_run=$(windows_vm_run_id) || fail 'Inicia Windows antes de conectar por RDP.'
  windows_vm_rdp_session "$user" '' "$vm_run" "$setup_pending"
  if [[ $keep_alive == false ]]; then
    # Dockur completes its own shutdown when Windows has already exited.
    current_run=$(windows_vm_run_id) || return 0
    [[ $(windows_vm_install_id) == "$install_id" && $current_run == "$vm_run" ]] ||
      fail 'La VM de Windows cambió durante el lanzamiento.'
    windows_vm_check_rdp_idle
    if ! windows_vm_priv down --after-rdp "$vm_run"; then
      current_run=$(windows_vm_run_id) || return 0
      [[ $current_run == "$vm_run" ]] || fail 'La VM de Windows cambió durante el lanzamiento.'
      fail 'No se pudo apagar Windows. Windows sigue encendido.'
    fi
  fi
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
  exec 8>"$1/omarchy-tool.lock"
  flock 8 && [[ $(windows_vm_install_id) == "$2" ]]
}

windows_vm_saved_account() {
  local install_id=$1 require_binding=${2:-false} marker="$STATE_DIR/windows-vm.secret-stored"
  local -a saved=()
  local account path items
  [[ -f $marker && ! -L $marker ]] || return 1
  mapfile -tn 2 saved <"$marker" || return 1
  account=${saved[0]:-}
  if [[ -n ${saved[1]:-} || $require_binding == true ]]; then
    [[ ${saved[1]:-} == "$install_id" && -n $account ]] || return 1
  fi
  if [[ -n $account ]]; then
    [[ ${#account} -le 64 && $account != *[[:cntrl:]]* ]] || return 1
    printf '%s\n' "$account"
    return
  fi
  # Older markers had no account name. Read just the attributes of an
  # unambiguous Secret Service item, using the usual lookup for the password.
  items=$(timeout 5 busctl --user --json=short call org.freedesktop.secrets /org/freedesktop/secrets \
    org.freedesktop.Secret.Service SearchItems 'a{ss}' 1 service omarchy-tool-windows 2>/dev/null) || return
  path=$(jq -er '[.data[][]] | select(length == 1) | .[0] | strings | select(startswith("/"))' <<<"$items") || return
  timeout 5 busctl --user --json=short get-property org.freedesktop.secrets "$path" \
    org.freedesktop.Secret.Item Attributes 2>/dev/null |
    jq -er '(.data | if type == "array" then .[0] else . end).account | strings'
}

windows_vm_remember_account() (
  local marker=$1 account=$2 install_id=$3 scratch
  umask 077
  mkdir -p -- "$STATE_DIR" || return
  scratch=$(mktemp -d -- "$STATE_DIR/.rdp-account.XXXXXX") || return
  trap 'rm -rf -- "$scratch"' EXIT
  printf '%s\n' "$account" "$install_id" >"$scratch/account" && mv -fT -- "$scratch/account" "$marker"
)

windows_vm_lookup_password() {
  local password_fd
  vm_password=''
  # Use a private pipe and a Bash read so the caller's signal traps can run
  # while Secret Service waits for the user. The password never goes on disk.
  exec {password_fd}< <(
    windows_vm_secret_command lookup -- service omarchy-tool-windows account "$1" </dev/null
  ) || return 1
  vm_child=$!
  if IFS= read -r -n 1026 -d '' vm_password <&"$password_fd"; then vm_password=''; fi
  exec {password_fd}<&-
  windows_vm_wait_child || vm_password=''
  vm_password=${vm_password%$'\n'}
  windows_vm_valid_password || { vm_password=''; return 1; }
}

windows_vm_valid_password() {
  [[ -n $vm_password && ${#vm_password} -le 1024 && $vm_password != *[[:cntrl:]]* ]]
}

windows_vm_save_password() {
  local user=$1 install_id=$2 lock=$3 keyring_fd status=0
  windows_vm_keyring_lock "$lock" || return 1
  if flock -u 8; then
    windows_vm_secret_run store --label='Omarchy Tool Windows VM' -- \
      service omarchy-tool-windows account "$user" < <(printf '%s' "$vm_password") || status=$?
    if ! flock 8 || [[ $(windows_vm_install_id) != "$install_id" ]]; then status=1; fi
  else
    status=1
  fi
  exec {keyring_fd}<&-
  return "$status"
}

windows_vm_forget_rejected_password() {
  local user=$1 install_id=$2 lock=$3 keyring_fd previous_password=$vm_password vm_password
  export -n previous_password vm_password
  windows_vm_keyring_lock "$lock" || return 0
  if flock -u 8; then
    if windows_vm_lookup_password "$user" && [[ $vm_password == "$previous_password" ]] &&
       [[ $(windows_vm_install_id) == "$install_id" ]]; then
      windows_vm_secret_run clear -- service omarchy-tool-windows account "$user" </dev/null || :
    fi
  fi
  exec {keyring_fd}<&-
}

windows_vm_password_warning() {
  local message
  message=$(tool_text 'No se pudo guardar la contraseña de Escritorio remoto en el llavero.')
  printf 'gfa-tool: %s\n' "$message" >&2
  tool_notify normal Windows "$message" 8>&- 9>&-
}

windows_vm_rdp() {
  local vm_child=''
  windows_vm_session_lock || fail 'No se pudo bloquear la sesión de Escritorio remoto.'
  (($# <= 2)) || fail 'Indica un usuario de Windows válido.'
  trap 'windows_vm_rdp_interrupted 129' HUP
  trap 'windows_vm_rdp_interrupted 130' INT
  trap 'windows_vm_rdp_interrupted 143' TERM
  windows_vm_rdp_session "${1:-}" "${2:-}" ''
}

windows_vm_rdp_session() {
  set +x
  set +a
  ulimit -c 0
  local user=$1 option=$2 expected_run=$3 setup_pending=${4:-false} marker="$STATE_DIR/windows-vm.secret-stored"
  local vm_password from_keyring=false install_id lock client rdp_status=0
  export -n vm_password
  [[ -n $user && ${#user} -le 64 && $user != *[[:cntrl:]]* ]] &&
    [[ -z $option || $option == --stdin ]] || fail 'Indica un usuario de Windows válido.'
  windows_vm_require
  [[ -n $(windows_vm_qemu_pid) ]] || fail 'Inicia Windows antes de conectar por RDP.'
  client=$(type -P xfreerdp3) || fail 'Instala FreeRDP para usar el escritorio remoto.'
  install_id=$(windows_vm_install_id) || return
  lock=$(tool_lock_dir "$STATE_DIR") || return
  exec 8>&-
  vm_password=''
  if [[ $option == --stdin ]]; then
    IFS= read -r -n 1025 -t 30 vm_password || fail 'Introduce la contraseña de Windows.'
  elif windows_vm_lookup_password "$user"; then
    from_keyring=true
  fi
  if [[ -z $vm_password && $setup_pending == true ]]; then
    keep_alive=true
    offer_console=false
    windows_vm_setup_console
    return
  fi
  if [[ -z $vm_password && -n $expected_run ]]; then
    fail 'Guarda tus credenciales de Windows conectándote desde GFA Tool.'
  fi
  if [[ -z $vm_password && -t 0 ]]; then
    printf '%s ' "$(tool_text 'Introduce la contraseña de Windows.')" >&2
    IFS= read -rs -n 1025 vm_password || true
    printf '\n' >&2
  fi
  windows_vm_valid_password || fail 'Introduce la contraseña de Windows.'
  windows_vm_rdp_relock "$lock" "$install_id" || fail 'La VM de Windows cambió durante el lanzamiento.'
  if [[ -n $expected_run ]]; then
    [[ $(windows_vm_run_id) == "$expected_run" ]] || fail 'La VM de Windows cambió durante el lanzamiento.'
    windows_vm_check_rdp_idle
  else
    [[ -n $(windows_vm_qemu_pid) ]] || fail 'Inicia Windows antes de conectar por RDP.'
  fi
  # The desktop session can run indefinitely. Release the mutation lock.
  exec 8>&-
  python3 -I "$TOOL_DIR/bin/windows-vm-rdp-session.py" "$client" < <(
    printf '%s\n' "/u:$user" "/p:$vm_password" /v:127.0.0.1:3389 /cert:tofu /sec:nla \
      /dynamic-resolution /clipboard /title:Windows /timeout:10000 -auto-reconnect
  ) &
  vm_child=$!
  windows_vm_wait_child || rdp_status=$?
  if ((rdp_status == 203)); then
    if [[ -z $expected_run || $keep_alive == true ]]; then
      rdp_status=0
    else
      # One-click shutdown requires an X11 window-close event.
      rdp_status=200
    fi
  fi
  case $rdp_status in
    0|2|3|5|11|12|201)
      # Removal may have finished during RDP. Recheck before saving credentials.
      if windows_vm_rdp_relock "$lock" "$install_id"; then
        if [[ $from_keyring == true ]] || windows_vm_save_password "$user" "$install_id" "$lock"; then
          windows_vm_remember_account "$marker" "$user" "$install_id" || windows_vm_password_warning
        else
          windows_vm_password_warning
        fi
      elif [[ $from_keyring == false ]]; then
        windows_vm_password_warning
      fi
      case $rdp_status in
        3) fail 'La sesión de Escritorio remoto se cerró por inactividad. Windows sigue encendido.' ;;
        5) fail 'Otra conexión de Escritorio remoto tomó el control. Windows sigue encendido.' ;;
        201) # FreeRDP disconnected without an X11 window close, e.g. during a guest restart.
          if [[ -n $expected_run ]]; then keep_alive=true; fi ;;
      esac ;;
    132|134|154)
      if [[ $from_keyring == true ]] && windows_vm_rdp_relock "$lock" "$install_id"; then
        windows_vm_forget_rejected_password "$user" "$install_id" "$lock"
      fi
      fail 'Windows rechazó las credenciales de RDP. Comprueba el usuario y la contraseña.' ;;
    145) fail 'Se canceló Escritorio remoto. Windows sigue encendido.' ;;
    127) fail 'Instala FreeRDP para usar el escritorio remoto.' ;;
    *)
      if [[ -n $expected_run ]]; then
        # An active connection can drop before QEMU finishes shutting down.
        local deadline=$((SECONDS + 60)) polls run
        for ((polls=0; ; polls++)); do
          if ! run=$(windows_vm_run_id); then
            if ((rdp_status == 200 || rdp_status == 202)); then
              keep_alive=true
              return 0
            fi
            break
          fi
          [[ $run == "$expected_run" ]] || fail 'La VM de Windows cambió durante el lanzamiento.'
          ((polls < 60 && SECONDS < deadline && (rdp_status == 200 || rdp_status == 202))) || break
          sleep 1
        done
        if ((rdp_status == 200)); then
          # The session ended without a window close and this VM is still running.
          keep_alive=true
          return 0
        fi
      fi
      fail 'No se pudo conectar por RDP. Comprueba que Escritorio remoto esté activo en Windows.' ;;
  esac
}

windows_vm_remove() {
  local option=${1:-} desktop="$APPLICATIONS_DIR/omarchy-tool-windows.desktop" icon lock keyring_fd
  icon=$(windows_vm_icon_path)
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
  lock=$(tool_lock_dir "$STATE_DIR") || return
  windows_vm_keyring_lock "$lock" || fail 'Espera a que termine la operación con el llavero de Windows.'
  if windows_vm_owned; then
    operation_progress - 'Desinstalando la VM de Windows'
    windows_vm_priv remove "$option" || fail 'No se pudo desinstalar la VM de Windows.'
  elif windows_vm_exists "$WINDOWS_VM_DIR/owner" || windows_vm_exists "$WINDOWS_VM_COMPOSE" ||
       [[ ! -f $desktop && ! -f $icon && ! -f $STATE_DIR/windows-vm.secret-stored ]]; then
    fail 'Windows no está instalado'
  fi
  if [[ $option == --delete-data ]]; then windows_vm_clear_certificate || return; fi
  windows_vm_clear_secret "$STATE_DIR" || fail 'Desbloquea el llavero y vuelve a desinstalar para borrar la contraseña.'
  rm -f -- "$desktop" "$icon" "$STATE_DIR/compose.applied" "$STATE_DIR/usb-live.state"
}

windows_vm_packages_remove() {
  [[ $# == 1 && $1 == --owned ]] || fail 'Opción de VM de Windows inválida.'
  operation_progress - 'Quitando los paquetes de la VM'
  windows_vm_priv packages-remove --owned || fail 'No se pudieron quitar los paquetes de la VM.'
}
