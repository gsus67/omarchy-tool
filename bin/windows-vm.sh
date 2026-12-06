#!/bin/bash
# Invoked through the protected dispatcher under its system lock.
set -euo pipefail
if ((EUID == 0)); then
  [[ ${BASH_SOURCE[0]} == /usr/local/lib/omarchy-tool/windows-vm.sh ]] || exit 1
  export PATH=/usr/bin:/usr/sbin
  unset HOME CDPATH
fi
helper_dir=${BASH_SOURCE[0]%/*}
# shellcheck source=bin/system-trust.sh
source "$helper_dir/system-trust.sh"
# shellcheck source=bin/windows-vm-paths.sh
source "$helper_dir/windows-vm-paths.sh"
# shellcheck source=bin/share-paths.sh
source "$helper_dir/share-paths.sh"
# shellcheck source=bin/localize.sh
source "$helper_dir/localize.sh"
# shellcheck source=bin/system-package.sh
source "$helper_dir/system-package.sh"
if ((EUID == 0)); then export LC_ALL=C.UTF-8; fi

vm_fail() {
  printf 'gfa-tool: %s\n' "$(tool_text "$@")" >&2
  exit 1
}

run_system() {
  if ((EUID == 0)); then
    env -i PATH=/usr/bin:/usr/sbin LC_ALL=C.UTF-8 DOCKER_HOST=unix:///run/docker.sock "$@"
  else
    "$@"
  fi
}

windows_vm_paths
vm_uid=${PKEXEC_UID:-}
kvm=/dev/kvm
firewall_unit=omarchy-tool-windows-firewall.service
systemd_dir=/etc/systemd/system
firewall_run=/run/omarchy-tool-firewall
if ((EUID != 0)) && [[ -v OMARCHY_TOOL_PRIV ]]; then
  vm_uid=$EUID
  kvm=${OMARCHY_TOOL_VM_KVM:-$kvm}
  systemd_dir=${OMARCHY_TOOL_VM_SYSTEMD:?}
  firewall_run=${OMARCHY_TOOL_VM_RUN:?}
fi
if [[ ${1:-} == firewall-boot ]]; then
  [[ $# == 1 && ! -v PKEXEC_UID ]] || exit 1
  windows_vm_exists "$WINDOWS_VM_COMPOSE" || exit 0
  vm_uid=$(windows_vm_trusted_owner) || vm_fail 'Permisos inseguros en los archivos de la VM.'
fi
if [[ ! $vm_uid =~ ^[1-9][0-9]{0,9}$ ]] || ((vm_uid >= 4294967295)); then
  vm_fail 'No se pudo identificar al usuario de la VM.'
fi
firewall_unit_path="$systemd_dir/$firewall_unit"
base=${WINDOWS_VM_DIR%/*}
store="$WINDOWS_VM_DIR/storage"
owner="$WINDOWS_VM_DIR/owner"
install_id="$WINDOWS_VM_DIR/install-id"
packages="$WINDOWS_VM_DIR/packages"
shared_parent="$WINDOWS_VM_DIR/users/$vm_uid"
shared="$shared_parent/shared"
project=omarchy-tool-windows

vm_directory() {
  local path=$1 mode=$2
  if ! windows_vm_exists "$path"; then
    system_trusted_tree "${path%/*}" || vm_fail 'Permisos inseguros en los archivos de la VM.'
    install -d -m "$mode" -- "$path"
  fi
  system_trusted_tree "$path" && [[ $(stat -c %a -- "$path") == "$mode" ]] ||
    vm_fail 'Permisos inseguros en los archivos de la VM.'
}

vm_storage_has_data() {
  [[ -d $store && -n $(find "$store" -mindepth 1 -maxdepth 1 -print -quit) ]]
}

vm_check_owner() {
  if windows_vm_exists "$WINDOWS_VM_DIR"; then
    system_trusted_tree "$WINDOWS_VM_DIR" || vm_fail 'Permisos inseguros en los archivos de la VM.'
  fi
  if windows_vm_exists "$owner"; then
    if [[ ! -f $owner ]] || ! system_trusted "$owner"; then
      vm_fail 'Permisos inseguros en los archivos de la VM.'
    fi
    [[ $(<"$owner") == "$vm_uid" ]] || vm_fail 'Esta VM pertenece a otro usuario.'
  elif windows_vm_exists "$WINDOWS_VM_COMPOSE" || windows_vm_exists "$store"; then
    vm_fail 'Permisos inseguros en los archivos de la VM.'
  fi
}

vm_no_omarchy() {
  if windows_vm_exists "$OMARCHY_COMPOSE" ||
     { ((EUID == 0)) && command -v omarchy >/dev/null 2>&1; }; then
    vm_fail 'Ya existe una instalación de Omarchy. Usa su gestor de Windows.'
  fi
}

vm_check_host() {
  [[ $(uname -m) == x86_64 ]] || vm_fail 'La VM de Windows requiere x86_64.'
  if [[ ! -c $kvm ]] && { ((EUID == 0)) || [[ ! -f $kvm ]]; }; then
    vm_fail 'La VM de Windows requiere /dev/kvm.'
  fi
  if ((EUID == 0)); then
    [[ -c /dev/net/tun ]] || vm_fail 'La VM de Windows requiere /dev/net/tun.'
  fi
}

vm_check_container() {
  local container
  container=$(run_system docker container ls -a --filter 'name=^/omarchy-windows$' \
    --format '{{.Label "com.docker.compose.project"}}:{{.Label "com.docker.compose.project.working_dir"}}')
  [[ -z $container || ( -f $owner && $container == "$project:$WINDOWS_VM_DIR" ) ]] ||
    vm_fail 'Ya existe un contenedor omarchy-windows ajeno a GFA Tool.'
}

vm_check_compose() {
  if [[ ! -f $owner || ! -f $WINDOWS_VM_COMPOSE ]] ||
     ! system_trusted "$WINDOWS_VM_COMPOSE" || [[ $(stat -c %a -- "$WINDOWS_VM_COMPOSE") != 600 ]]; then
    vm_fail 'Permisos inseguros en los archivos de la VM.'
  fi
}

vm_compose() (
  vm_check_compose
  cd -- "$WINDOWS_VM_DIR"
  vm_check_container
  run_system docker-compose --project-directory "$WINDOWS_VM_DIR" --project-name "$project" \
    --file "$WINDOWS_VM_COMPOSE" --env-file /dev/null "$@"
)

vm_atomic() (
  local path=$1 mode=$2 scratch
  umask 077
  scratch=$(mktemp -d -- "${path%/*}/.omarchy-tool-write.XXXXXX") || return 1
  trap 'rm -rf -- "$scratch"' EXIT
  cat >"$scratch/value" && chmod "$mode" -- "$scratch/value" || return 1
  mv -fT -- "$scratch/value" "$path"
)

vm_prepare() {
  local package
  local -a missing=() names=()
  vm_no_omarchy
  vm_check_host
  for package in docker docker-compose freerdp nftables; do
    run_system "${distro_query[@]}" "$(distro_package_name "$package")" >/dev/null 2>&1 || missing+=("$package")
  done
  vm_directory "$base" 755
  vm_directory "$WINDOWS_VM_DIR" 755
  if (("${#missing[@]}")); then
    # Retain the ownership of packages installed in earlier attempts.
    if windows_vm_exists "$packages"; then
      if [[ ! -f $packages ]] || ! system_trusted "$packages"; then
        vm_fail 'Permisos inseguros en los archivos de la VM.'
      fi
    fi
    distro_supported || vm_fail "$DISTRO_UNSUPPORTED"
    # The record keeps Tool's names; each distribution maps them.
    names=()
    for package in "${missing[@]}"; do names+=("$(distro_package_name "$package")"); done
    run_system "${distro_install[@]}" "${names[@]}" </dev/null
    {
      if [[ -f $packages ]]; then cat -- "$packages"; fi
      printf '%s\n' "${missing[@]}"
    } | sort -u | vm_atomic "$packages" 600
  fi
  run_system systemctl enable --now docker.socket
  vm_check_container
}

vm_firewall_entrypoint() {
  local start=${1:-'/bin/bash /run/omarchy-tool-firewall/start'}
  cat <<COMPOSE
    entrypoint: ["/bin/bash", "-ec", "test -f /run/omarchy-tool-firewall/ready || { echo 'Windows VM firewall is unavailable. Cortafuegos de la VM de Windows no disponible.' >&2; exit 1; }; exec $start"]
COMPOSE
}

vm_startup_script() {
  printf 'startup_error=%q\n' "$(tool_text 'No se pudieron proteger los permisos de las carpetas compartidas de la VM de Windows.')"
  cat <<'SCRIPT'
set -eu
samba=/run/samba.sh
unpatched='    empty="Y"'
patched='    empty="N" # omarchy-tool'
fail() {
  printf '%s\n' "$startup_error" >&2
  exit 1
}
# With the pinned Dockur image, only empty shares take the chmod/chown
# branches. Keep that flag off even if a bind was emptied after host checks.
if grep -Fxq -- "$unpatched" "$samba"; then
  [[ $(grep -Fxc -- "$unpatched" "$samba") == 1 ]] || fail
  sed -i "s/^$unpatched\$/$patched/" "$samba" || fail
fi
[[ $(grep -Fxc -- "$patched" "$samba") == 1 ]] || fail
exec /usr/bin/tini -s /run/entry.sh
SCRIPT
}

vm_firewall_mount() {
  cat <<COMPOSE
      - type: bind
        source: $firewall_run
        target: /run/omarchy-tool-firewall
        read_only: true
        bind:
          create_host_path: false
COMPOSE
}

vm_firewall_network() {
  cat <<'COMPOSE'
networks:
  default:
    driver: bridge
    driver_opts:
      com.docker.network.bridge.name: ot-windows
COMPOSE
}

vm_firewall_configured() {
  grep -Fxq -- "$(vm_firewall_entrypoint "$@")" "$WINDOWS_VM_COMPOSE" &&
    grep -Fxq '      com.docker.network.bridge.name: ot-windows' "$WINDOWS_VM_COMPOSE" &&
    grep -Fxq '    restart: "no"' "$WINDOWS_VM_COMPOSE"
}

vm_firewall_migrate() {
  local entry old_entry old_start='/usr/bin/tini -s /run/entry.sh'
  entry=$(vm_firewall_entrypoint)
  old_entry=$(vm_firewall_entrypoint "$old_start")
  # Recreate the old container and its default bridge. Keep app-managed
  # mounts, hardware settings and disk in the existing protected Compose.
  vm_compose down
  if vm_firewall_configured "$old_start"; then
    awk -v old="$old_entry" -v entry="$entry" '$0 == old { $0 = entry } { print }' "$WINDOWS_VM_COMPOSE" |
      vm_atomic "$WINDOWS_VM_COMPOSE" 600
    return
  fi
  if [[ $(grep -Fxc '    restart: "no"' "$WINDOWS_VM_COMPOSE") != 1 ||
        $(grep -Fxc '    volumes:' "$WINDOWS_VM_COMPOSE") != 1 ]] ||
     grep -Eq '^(networks:|    (entrypoint|network_mode|networks):)' "$WINDOWS_VM_COMPOSE"; then
    vm_fail 'No se pudo migrar la configuración de la consola de Windows.'
  fi
  {
    awk -v entry="$entry" -v guard="$(vm_firewall_mount)" '
      { print }
      $0 == "    restart: \"no\"" { print entry }
      $0 == "    volumes:" { print guard }
    ' "$WINDOWS_VM_COMPOSE"
    vm_firewall_network
  } | vm_atomic "$WINDOWS_VM_COMPOSE" 600
}

vm_firewall_apply() {
  # Lookup by name works before Docker creates the bridge and after Docker
  # recreates it. Check local sockets before either DNAT or docker-proxy loses
  # the client UID, and the VM bridge again after DNAT reroutes the packet.
  if ! windows_vm_exists "$firewall_run"; then
    system_trusted_tree "${firewall_run%/*}" && install -d -m 755 -- "$firewall_run" || return 1
  fi
  system_trusted_tree "$firewall_run" && [[ $(stat -c %a -- "$firewall_run") == 755 ]] || return 1
  rm -f -- "$firewall_run/ready" || return 1
  vm_startup_script | vm_atomic "$firewall_run/start" 644 || return 1
  if ! run_system nft --file - <<RULES
destroy table inet omarchy_tool_windows
table inet omarchy_tool_windows {
  chain owner_only {
    meta skuid { 0, $vm_uid } return
    drop
  }
  chain before_docker_output {
    type filter hook output priority raw; policy accept;
    fib daddr type local tcp dport 8006 jump owner_only
  }
  chain vm_output {
    type filter hook output priority filter; policy accept;
    oifname "ot-windows" tcp dport { 5900, 8006 } jump owner_only
  }
  chain before_docker_input {
    type filter hook prerouting priority raw; policy accept;
    iifname != "lo" fib daddr type local tcp dport 8006 drop
  }
  chain vm_forward {
    type filter hook forward priority filter; policy accept;
    oifname "ot-windows" tcp dport { 5900, 8006 } drop
  }
}
RULES
  then
    return 1
  fi
  run_system nft list table inet omarchy_tool_windows >/dev/null || return 1
  vm_atomic "$firewall_run/ready" 644 </dev/null
}

vm_firewall_install() {
  system_trusted_tree "$systemd_dir" || return 1
  if windows_vm_exists "$firewall_unit_path"; then
    [[ -f $firewall_unit_path ]] && system_trusted "$firewall_unit_path" || return 1
  else
    vm_atomic "$firewall_unit_path" 644 <<'UNIT' || return 1
[Unit]
Description=Omarchy Tool Windows VM console firewall
After=nftables.service firewalld.service

[Service]
Type=oneshot
ExecStart=/usr/bin/bash /usr/local/lib/omarchy-tool/root.sh windows-vm firewall-boot
NoNewPrivileges=yes
ProtectSystem=full
ProtectHome=yes
CapabilityBoundingSet=CAP_NET_ADMIN

[Install]
WantedBy=multi-user.target
UNIT
  fi
  run_system systemctl enable --quiet "$firewall_unit" || return 1
  vm_firewall_apply
}

vm_firewall_remove() {
  # VM teardown has already removed its container and published ports.
  windows_vm_exists "$firewall_unit_path" || return 0
  [[ -f $firewall_unit_path ]] && system_trusted_tree "$systemd_dir" && system_trusted "$firewall_unit_path" || return 1
  if windows_vm_exists "$firewall_run"; then
    system_trusted_tree "$firewall_run" || return 1
    rm -f -- "$firewall_run/ready" "$firewall_run/start" || return 1
  fi
  run_system systemctl disable --quiet "$firewall_unit" || return 1
  run_system nft --file - <<<'destroy table inet omarchy_tool_windows' || return 1
  rm -- "$firewall_unit_path" || return 1
  if [[ -d $firewall_run ]]; then rmdir -- "$firewall_run" || return 1; fi
  run_system systemctl daemon-reload
}

vm_write_compose() {
  local ram cores disk free mem disk_needed
  vm_no_omarchy
  vm_check_host
  vm_check_container
  if windows_vm_exists "$WINDOWS_VM_COMPOSE"; then
    vm_fail 'La VM de Windows ya está instalada.'
  fi
  if ! IFS=' ' read -r ram cores disk ||
     [[ ! $ram =~ ^[1-9][0-9]{0,2}$ || ! $cores =~ ^[1-9][0-9]{0,2}$ || ! $disk =~ ^[1-9][0-9]{1,3}$ ]] ||
     ((ram < 4 || disk < 64)); then
    vm_fail 'Indica RAM, núcleos y tamaño de disco válidos.'
  fi
  mem=$(awk '/^MemTotal:/ { print int($2 / 1048576 + 0.5); exit }' /proc/meminfo)
  ((ram < mem && cores <= $(nproc))) || vm_fail 'La VM supera la RAM o los núcleos disponibles.'
  if windows_vm_exists "$store"; then
    vm_directory "$store" 700
  fi
  free=$(df -B1 --output=avail -- "$WINDOWS_VM_DIR" | tail -n1)
  if vm_storage_has_data; then
    disk_needed=10
  else
    disk_needed=$((disk + 10))
  fi
  ((free >= disk_needed * 1024 ** 3)) || vm_fail 'No hay espacio suficiente para la VM y su descarga.'
  if [[ ! -f $owner ]]; then
    printf '%s\n' "$vm_uid" | vm_atomic "$owner" 644
  fi
  vm_directory "$store" 700
  vm_directory "$WINDOWS_VM_DIR/users" 755
  if ! windows_vm_exists "$shared_parent"; then
    vm_directory "$shared_parent" 700
  fi
  system_trusted_tree "$shared_parent" || vm_fail 'Permisos inseguros en los archivos de la VM.'
  # Only this account can traverse the root-owned parent, even if software
  # changes the permissions of files inside the bind mount.
  setfacl -m "u:$vm_uid:--x" -- "$shared_parent"
  if ! windows_vm_exists "$shared"; then
    install -d -m 0700 -o "$vm_uid" -- "$shared"
  fi
  vm_check_shared
  vm_atomic "$install_id" 644 </proc/sys/kernel/random/uuid
  vm_atomic "$WINDOWS_VM_COMPOSE" 600 <<COMPOSE
services:
  windows:
    image: docker.io/dockurr/windows:6.06@sha256:16fd7c39a3e48bb946d29c59dc6015942e5b900a1fa5d7e5552053bfc48ee2ea
    container_name: omarchy-windows
    restart: "no"
$(vm_firewall_entrypoint)
    stop_grace_period: 2m
    environment:
      VERSION: "11"
      MANUAL: "Y"
      RAM_SIZE: "${ram}G"
      CPU_CORES: "$cores"
      DISK_SIZE: "${disk}G"
      ARGUMENTS: ""
    cap_add:
      - NET_ADMIN
    devices:
      - /dev/kvm
      - /dev/net/tun
    ports:
      - "127.0.0.1:8006:8006"
      - "127.0.0.1:3389:3389/tcp"
      - "127.0.0.1:3389:3389/udp"
    volumes:
$(vm_firewall_mount)
      - $store:/storage
      - $shared:/shared
$(vm_firewall_network)
COMPOSE
}

vm_check_shared() {
  system_trusted_tree "$shared_parent" && [[ -d $shared && ! -L $shared &&
    $(stat -c '%u %a' -- "$shared") == "$vm_uid 700" ]] ||
    vm_fail 'Permisos inseguros en los archivos de la VM.'
}

vm_up() {
  local start=$1 migrate=false paths path entry
  vm_no_omarchy
  vm_check_host
  vm_check_shared
  vm_directory "$store" 700
  vm_check_compose
  if ! vm_firewall_configured; then
    migrate=true
    start=true
  fi
  paths=$(windows_vm_extra_shares "$WINDOWS_VM_COMPOSE")
  if [[ -n $paths ]]; then
    while IFS= read -r path; do
      [[ -z $(share_path_reason "$path") ]] || vm_fail 'Una carpeta compartida de la VM ya no es segura o no está disponible.'
      if [[ $start == true ]]; then
        entry=$(find -P "$path" -mindepth 1 -maxdepth 1 -printf x -quit) ||
          vm_fail 'Una carpeta compartida de la VM ya no es segura o no está disponible.'
        [[ -n $entry ]] || vm_fail 'La carpeta compartida de la VM de Windows está vacía: %1. Añade un archivo o deja de compartirla.' "$path"
      fi
    done <<<"$paths"
  fi
  if [[ $migrate == true ]]; then
    vm_firewall_migrate
  fi
  if ! vm_firewall_install; then
    # Revoke out-of-app starts, and stop a previously running VM when its
    # protection cannot be checked. Preserve Compose and disk for a retry.
    if system_trusted_tree "$firewall_run"; then rm -f -- "$firewall_run/ready"; fi
    if ! vm_compose down; then
      vm_fail 'No se pudo comprobar el cortafuegos ni detener la VM de Windows.'
    fi
    vm_fail 'No se pudo comprobar el cortafuegos de la VM de Windows.'
  fi
  if [[ $start == true ]]; then vm_compose up -d; fi
}

vm_remove() {
  if windows_vm_exists "$store"; then
    vm_directory "$store" 700
  fi
  if windows_vm_exists "$WINDOWS_VM_COMPOSE"; then
    vm_compose down
  fi
  if [[ -f $owner ]]; then
    vm_firewall_remove || vm_fail 'No se pudo retirar el cortafuegos de la VM de Windows.'
  fi
  if [[ $1 == --delete-data && -d $store ]]; then
    if ! awk -v store="$store" '$5 == store || index($5, store "/") == 1 { mounted = 1 } END { exit mounted }' /proc/self/mountinfo; then
      vm_fail 'El disco de la VM está montado.'
    fi
    find "$store" -xdev -depth -delete
  fi
  # The GUI cannot inspect the contents of the protected 0700 storage.
  if [[ $1 == --keep-data ]] && vm_storage_has_data; then
    vm_atomic "$WINDOWS_VM_DIR/retained-disk" 600 </dev/null
  else
    if [[ -d $store ]]; then rmdir -- "$store"; fi
    rm -f -- "$WINDOWS_VM_DIR/retained-disk"
  fi
  rm -f -- "$WINDOWS_VM_COMPOSE" "$install_id"
  if ! windows_vm_exists "$store"; then rm -f -- "$owner"; fi
}

vm_usb() {
  local info container label path
  vm_check_compose
  info=$(run_system docker inspect --format \
    '{{.Id}} {{index .Config.Labels "com.docker.compose.project"}} {{index .Config.Labels "com.docker.compose.project.working_dir"}}' \
    -- omarchy-windows) || vm_fail 'Windows no está abierto'
  read -r container label path <<<"$info"
  [[ $container =~ ^[0-9a-f]{64}$ && $label == "$project" && $path == "$WINDOWS_VM_DIR" ]] ||
    vm_fail 'Ya existe un contenedor omarchy-windows ajeno a GFA Tool.'
  run_system env OMARCHY_TOOL_USB_CONTAINER="$container" /usr/bin/bash "$helper_dir/usb-live.sh" "$@"
}

vm_remove_packages() {
  local package
  local -a owned=()
  windows_vm_exists "$WINDOWS_VM_COMPOSE" && vm_fail 'Desinstala primero la VM de Windows.'
  windows_vm_exists "$packages" || return 0
  if [[ ! -f $packages ]] || ! system_trusted "$packages"; then
    vm_fail 'Permisos inseguros en los archivos de la VM.'
  fi
  while IFS= read -r package; do
    case $package in
      docker|docker-compose|freerdp|nftables)
        package=$(distro_package_name "$package")
        # The exact-name query distro_package_remove uses: on Fedora,
        # --whatprovides could match another package and rpm -e would fail.
        if run_system "${distro_owned_query[@]}" "$package" >/dev/null 2>&1; then owned+=("$package"); fi ;;
      *) vm_fail 'Permisos inseguros en los archivos de la VM.' ;;
    esac
  done <"$packages"
  if (("${#owned[@]}")); then run_system "${distro_remove[@]}" "${owned[@]}" </dev/null; fi
  rm -- "$packages"
}

vm_check_owner
if [[ ${1:-} == usb ]]; then
  vm_usb "${@:2}"
  exit
fi
case "${1:-}:$#" in
  prepare:1) vm_prepare ;;
  write-compose:1)
    [[ -d $WINDOWS_VM_DIR ]] || vm_fail 'Prepara primero la VM de Windows.'
    vm_write_compose ;;
  up:1) vm_up true ;;
  firewall:1) vm_up false ;;
  up:2|firewall:2)
    [[ $2 == --boot-state ]] || exit 2
    start=false
    if [[ $1 == up ]]; then start=true; fi
    vm_up "$start" >&2
    # Dockur 6.06 writes windows.boot on container shutdown. A newly installed
    # guest can accept RDP before the marker exists. Keep storage private.
    if [[ -f $store/windows.boot && ! -L $store/windows.boot ]]; then
      printf '%s\n' windows-booted
    fi ;;
  firewall-boot:1)
    vm_check_compose
    if ! vm_firewall_configured || ! vm_firewall_apply; then
      vm_fail 'No se pudo comprobar el cortafuegos de la VM de Windows.'
    fi ;;
  down:1) vm_compose stop ;;
  down:3)
    [[ $2 == --after-rdp && $3 =~ ^[1-9][0-9]*:[1-9][0-9]*$ ]] || exit 2
    # Recheck after authorization, which may have kept the launcher waiting.
    peers=$(run_system ss -Hnt state established '( dst 127.0.0.1 and dport = :3389 )') || exit 1
    [[ -z $peers ]] || exit 1
    current_run=$(windows_vm_run_id) || exit 0
    [[ $current_run == "$3" ]] || vm_fail 'La VM de Windows cambió durante el lanzamiento.'
    vm_compose stop ;;
  remove:2)
    [[ $2 == --keep-data || $2 == --delete-data ]] || vm_fail 'Confirma si quieres borrar el disco de la VM.'
    vm_remove "$2" ;;
  packages-remove:2)
    [[ $2 == --owned ]] || exit 2
    vm_remove_packages ;;
  *) exit 2 ;;
esac
