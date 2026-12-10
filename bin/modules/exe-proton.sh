# shellcheck shell=bash
# Module: exe-proton. Package privilege is separate from all user-session work.
EXE_PROTON_STATE="$STATE_DIR/exe-proton"
EXE_PROTON_ENTRY="${OMARCHY_TOOL_APPLICATIONS_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/applications}/omarchy-tool-run-exe.desktop"
# Fedora's repositories may lack umu-launcher. Its official zipapp then goes to
# the user's own folders, without privileges: the program to EXE_PROTON_UMU_DIR
# and a small umu-run that runs it to ~/.local/bin. The record holds the path of
# that umu-run; exe-proton-cleanup.sh reads it to remove both.
EXE_PROTON_UMU_URL=https://github.com/Open-Wine-Components/umu-launcher/releases/download/1.4.4/umu-launcher-1.4.4-zipapp.tar
EXE_PROTON_UMU_SHA256=eb590691841f7fad3fc3ad8fd5db4ccb87849fe7948e62b28ece7a4ee48cc851
EXE_PROTON_UMU_DIR="$STATE_DIR/umu"
EXE_PROTON_UMU_WRAPPER="$HOME/.local/bin/umu-run"
EXE_PROTON_UMU_RECORD="$EXE_PROTON_STATE/umu-zipapp"
# The cleanup script looks for this same line.
EXE_PROTON_UMU_MARK='# Added by gfa-tool: runs its own copy of umu-launcher.'

# It installs umu-launcher, so only where bin/distro/ knows the package manager.
exe_proton_available() {
  distro_supported
}

exe_proton_enabled() {
  [[ $(config_get '.modules["exe-proton"].enabled // false') == true ]]
}

exe_proton_adoptable() {
  python3 "$TOOL_DIR/bin/exe-proton-mime.py" adoptable "$EXE_PROTON_STATE"
}

exe_proton_apply() {
  if exe_proton_enabled; then
    exe_proton_install
  elif [[ -d $EXE_PROTON_STATE && $(config_get '.modules["exe-proton"].installPending // false') != true ]]; then
    bash "$TOOL_DIR/bin/exe-proton-cleanup.sh" "$EXE_PROTON_STATE" "$TOOL_DIR" ||
      fail 'no se pudo desactivar Proton'
  fi
}

# Whether ~/.local/bin/umu-run is the one this module writes.
exe_proton_umu_wrapper_own() {
  [[ -f $EXE_PROTON_UMU_WRAPPER && ! -L $EXE_PROTON_UMU_WRAPPER ]] &&
    grep -qxF -- "$EXE_PROTON_UMU_MARK" "$EXE_PROTON_UMU_WRAPPER"
}

# umu-launcher is there: the distribution's package or this module's zipapp.
exe_proton_umu_ready() {
  distro_package_installed umu-launcher && return 0
  [[ -f $EXE_PROTON_UMU_RECORD && -x $EXE_PROTON_UMU_DIR/umu-run && -x $EXE_PROTON_UMU_WRAPPER ]] &&
    exe_proton_umu_wrapper_own
}

# Downloads and installs the zipapp. Prints the reason (a message key) if it
# fails. A subshell, so its scratch folder always goes away. Only one file is
# taken from the archive, as a stream: tar never writes a path or follows a
# link that comes in it.
exe_proton_umu_zipapp() (
  local scratch archive sum members member
  if [[ -e $EXE_PROTON_UMU_WRAPPER || -L $EXE_PROTON_UMU_WRAPPER ]] && ! exe_proton_umu_wrapper_own; then
    printf '%s\n' 'Ya hay otro umu-run en ~/.local/bin. Muévelo o quítalo y vuelve a intentarlo.'
    exit 1
  fi
  if ! command -v curl >/dev/null; then
    printf '%s\n' 'Instala curl para descargar umu-launcher.'
    exit 1
  fi
  scratch=$(mktemp -d -- "$STATE_DIR/.umu.XXXXXX") || { printf '%s\n' 'no se pudo instalar umu-launcher'; exit 1; }
  trap 'rm -rf -- "$scratch"' EXIT
  archive="$scratch/umu.tar"
  if ! curl --proto '=https' --proto-redir '=https' --fail --location --silent --show-error \
    --connect-timeout 20 --max-time 600 --output "$archive" -- "$EXE_PROTON_UMU_URL" >&2; then
    printf '%s\n' 'No se pudo descargar umu-launcher. Revisa la conexión y vuelve a intentarlo.'
    exit 1
  fi
  if ! sum=$(sha256sum -- "$archive") || [[ ${sum%% *} != "$EXE_PROTON_UMU_SHA256" ]]; then
    printf '%s\n' 'La descarga de umu-launcher no coincide con su suma SHA-256. No se instaló nada.'
    exit 1
  fi
  if ! {
    members=$(tar -tf "$archive") &&
      member=$(grep -m1 -xE '(\./)?(umu/)?umu-run' <<<"$members") &&
      mkdir -- "$scratch/umu" &&
      tar -xOf "$archive" -- "$member" >"$scratch/umu/umu-run" &&
      [[ -s $scratch/umu/umu-run ]] &&
      printf '#!/bin/bash\n%s\nexec %q "$@"\n' "$EXE_PROTON_UMU_MARK" "$EXE_PROTON_UMU_DIR/umu-run" >"$scratch/umu-run" &&
      chmod 0755 -- "$scratch/umu" "$scratch/umu/umu-run" "$scratch/umu-run" &&
      mkdir -p -- "${EXE_PROTON_UMU_WRAPPER%/*}" &&
      # Recorded first, so an interrupted install can still be removed.
      printf '%s\n' "$EXE_PROTON_UMU_WRAPPER" >"$EXE_PROTON_UMU_RECORD" &&
      rm -rf -- "$EXE_PROTON_UMU_DIR" &&
      mv -T -- "$scratch/umu" "$EXE_PROTON_UMU_DIR" &&
      mv -fT -- "$scratch/umu-run" "$EXE_PROTON_UMU_WRAPPER"
  } >&2; then
    printf '%s\n' 'no se pudo instalar umu-launcher'
    exit 1
  fi
)

exe_proton_umu_download() {
  local reason
  operation_progress 40 'Descargando umu-launcher'
  reason=$(exe_proton_umu_zipapp) || fail "$reason"
}

# The distribution's 32-bit libraries (bin/distro/) that are not installed,
# one per line. The names carry their architecture, so they are exact.
exe_proton_libraries_missing() {
  local library
  for library in "${distro_proton_libraries[@]}"; do
    "${distro_owned_query[@]}" "$library" >/dev/null 2>&1 || printf '%s\n' "$library"
  done
}

# exe_proton_packages_run [--libraries]: the privileged transaction. Each
# package it installs leaves its own mark; those already there leave none.
exe_proton_packages_run() {
  local library
  local -a marks=("$EXE_PROTON_STATE/umu-installed" umu-launcher)
  for library in "${distro_proton_libraries[@]}"; do
    mkdir -p -- "$EXE_PROTON_STATE/libraries" || return
    marks+=("$EXE_PROTON_STATE/libraries/$library" "$library")
  done
  system_run_install "${marks[@]}" -- proton-package install "$@"
}

# exe_proton_packages_install <umu: true|false> [library]...: installs
# umu-launcher and the missing libraries in one transaction, so with one
# prompt. Only Fedora has libraries, and only it falls back to the zipapp when
# no repository has umu-launcher; it asks dnf first: no password prompt for a
# package it lacks.
exe_proton_packages_install() {
  local umu=$1 library status=0 message='no se pudo instalar umu-launcher' lacking=''
  shift
  if (($# > 0)); then message='no se pudieron instalar los paquetes que necesita Proton'; fi
  # A package that is gone is no longer ours, even if it comes back.
  for library in "$@"; do rm -f -- "$EXE_PROTON_STATE/libraries/$library" || return; done
  if [[ $umu == true ]]; then
    operation_progress 20 'Instalando umu-launcher'
    rm -f -- "$EXE_PROTON_STATE/umu-installed" || return
    if distro_package_missing umu-launcher; then
      exe_proton_umu_download
      umu=false
    fi
  fi
  if [[ $umu == true ]]; then
    exe_proton_packages_run || status=$?
    if ((status == DISTRO_NOT_IN_REPOS)); then
      lacking=$(exe_proton_packages_lacking "$@")
      if [[ $DISTRO_ID == fedora && -z $lacking ]]; then
        # The libraries are there, so it is umu-launcher after all.
        exe_proton_umu_download
        umu=false status=0
      fi
    fi
  fi
  if [[ $umu == false ]] && (($# > 0)); then
    operation_progress 60 'Instalando las bibliotecas de 32 bits'
    exe_proton_packages_run --libraries || status=$?
    if ((status == DISTRO_NOT_IN_REPOS)); then lacking=$(exe_proton_packages_lacking "$@"); fi
  fi
  if [[ -n $lacking ]]; then fail "$(distro_install_error "$lacking" "$status" "$message")"; fi
  ((status == 0)) || fail "$message"
  if [[ $umu == true ]] && ! distro_package_installed umu-launcher; then fail "$message"; fi
  [[ -z $(exe_proton_libraries_missing) ]] || fail "$message"
}

# Which of these packages no repository has, as "a, b".
exe_proton_packages_lacking() {
  local package names=''
  for package in "$@"; do
    if distro_package_missing "$package"; then names+="${names:+, }$package"; fi
  done
  printf '%s\n' "$names"
}

exe_proton_install() {
  local reason compat version install_umu=false prepare=true
  local -a compat_dirs libraries
  command -v xdg-mime >/dev/null || fail 'Instala xdg-utils para configurar los tipos MIME de Windows.'
  distro_supported || fail "$DISTRO_UNSUPPORTED"
  if ! exe_proton_umu_ready; then
    install_umu=true
    reason=$(distro_package_ready umu-launcher) || fail "$reason"
  fi
  mapfile -t libraries < <(exe_proton_libraries_missing)

  # Preserve the original directories across reapply for download ownership.
  if [[ -f $EXE_PROTON_STATE/compat-dirs ]]; then
    mapfile -t compat_dirs <"$EXE_PROTON_STATE/compat-dirs" || return
  else
    compat="${UMU_FOLDERS_PATH:-${XDG_DATA_HOME:-$HOME/.local/share}}"
    compat_dirs=("$compat/umu/compatibilitytools" "$compat/Steam/compatibilitytools.d")
  fi
  if [[ -f $EXE_PROTON_STATE/queued ]]; then
    prepare=false
  else
    for compat in "${compat_dirs[@]}"; do
      for version in "$compat"/GE-Proton*; do
        if [[ -d $version ]]; then
          prepare=false
          break 2
        fi
      done
    done
  fi
  if [[ $prepare == true ]]; then
    if ! command -v systemd-run >/dev/null || ! systemctl --user show --property=Version --value >/dev/null 2>&1; then
      fail 'Inicia una sesión de usuario de systemd para preparar GE-Proton.'
    fi
  fi

  install_uninstaller || return
  # Record the install intent before changing state. Disabled modules without
  # this flag can still have an uninstall to retry, including older installs.
  if ! exe_proton_enabled; then
    config_update '.modules["exe-proton"].installPending = true'
  fi
  mkdir -p -- "$EXE_PROTON_STATE" || return
  rm -f -- "$EXE_PROTON_STATE/package.sh" || return
  install -m 0644 -- "$TOOL_DIR/bin/exe-proton-cleanup.sh" "$EXE_PROTON_STATE/cleanup.sh" || return
  install -m 0644 -- "$TOOL_DIR/bin/exe-proton-mime.py" "$EXE_PROTON_STATE/mime.py" || return
  install -m 0644 -- "$TOOL_DIR/bin/exe-proton-prepare.sh" "$EXE_PROTON_STATE/prepare.sh" || return
  install -m 0755 -- "$TOOL_DIR/bin/run-exe.sh" "$EXE_PROTON_STATE/run-exe" || return
  if [[ $install_umu == true ]] || ((${#libraries[@]} > 0)); then
    exe_proton_packages_install "$install_umu" "${libraries[@]}" || return
  fi
  operation_progress 80 'Configurando los tipos de archivo'
  python3 "$EXE_PROTON_STATE/mime.py" apply "$EXE_PROTON_STATE" || fail 'no se pudieron configurar los tipos MIME de Windows'

  if [[ ! -f $EXE_PROTON_STATE/compat-dirs ]]; then
    printf '%s\n' "${compat_dirs[@]}" >"$EXE_PROTON_STATE/compat-dirs" || return
  fi
  if [[ $prepare == true ]]; then
    touch -- "$EXE_PROTON_STATE/queued" || return
    if ! systemd-run --user --collect --no-block --unit=omarchy-tool-exe-proton-prepare \
      --property=KillMode=control-group --expand-environment=no \
      --setenv="HOME=$HOME" --setenv="PATH=$PATH" \
      --setenv="XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}" \
      --setenv="XDG_CACHE_HOME=${XDG_CACHE_HOME:-$HOME/.cache}" \
      --setenv="UMU_FOLDERS_PATH=${UMU_FOLDERS_PATH:-${XDG_DATA_HOME:-$HOME/.local/share}}" \
      --setenv="LANG=${LANG:-en}" --setenv="LC_ALL=${LC_ALL:-}" --setenv="LC_MESSAGES=${LC_MESSAGES:-}" \
      /usr/bin/bash "$EXE_PROTON_STATE/prepare.sh" "$HOME/.local/share/umu/default"; then
      rm -f -- "$EXE_PROTON_STATE/queued"
      fail 'no se pudo iniciar la preparación de GE-Proton'
    fi
  fi
}

exe_proton_status() {
  local enabled=false applied=false
  exe_proton_enabled && enabled=true
  if [[ $enabled == true ]]; then
    if [[ -x $EXE_PROTON_STATE/run-exe && -f $EXE_PROTON_ENTRY && -f $EXE_PROTON_STATE/defaults.json ]] &&
      exe_proton_umu_ready && [[ -z $(exe_proton_libraries_missing) ]]; then
      applied=true
    fi
  elif [[ ! -d $EXE_PROTON_STATE && ! -e $EXE_PROTON_ENTRY ]]; then
    applied=true
  fi
  jq -n --argjson enabled "$enabled" --argjson applied "$applied" \
    '{enabled: $enabled, applied: $applied, summary: (if $enabled then "Activado" else "Desactivado" end)}'
}

exe_proton_enable() {
  # Keep the previous choice on failure and retain any ownership data for retry.
  exe_proton_install
  config_update '.modules["exe-proton"] |= (.enabled = true | del(.installPending))'
}

exe_proton_disable() {
  config_update '.modules["exe-proton"] |= (.enabled = false | del(.installPending))'
  exe_proton_apply
}

# Copies of the prefix's data. Reads print the helper's JSON for the page;
# they work with the module off, because switching it off keeps the prefix.
exe_proton_saves_helper() {
  python3 "$TOOL_DIR/bin/exe-proton-saves.py" "$@"
}

exe_proton_saves_list() {
  exe_proton_saves_helper list
}

exe_proton_saves_preview() {
  exe_proton_saves_helper preview "${1:-}"
}

# The panel may have closed meanwhile, so the outcome always ends in a notification.
exe_proton_saves_change() {
  local action=$1 message output
  shift
  if output=$(exe_proton_saves_helper "$action" "$@"); then
    case $action in
      save) message=$(tool_text 'Partidas y datos guardados.') ;;
      load) message=$(tool_text 'Partidas y datos cargados. Se conservó una copia previa.') ;;
    esac
    operation_notice normal "$message"
    return 0
  fi
  message=$(exe_proton_saves_error "$output")
  operation_notice critical "$message"
  fail "$message"
}

# The helper's error, in the user's language.
exe_proton_saves_error() {
  local message
  message=$(jq -r '.error // empty' <<<"$1" 2>/dev/null || true)
  tool_text "${message:-no se pudo completar la copia}"
}

exe_proton_saves_save() {
  exe_proton_saves_change save
}

exe_proton_saves_load() {
  [[ -n ${1:-} ]] || fail "$(tool_text 'falta el nombre de la copia')"
  exe_proton_saves_change load "$1"
}

# exe-proton saves-folder PATH: "" goes back to the default folder.
exe_proton_saves_folder() {
  local output folder
  output=$(exe_proton_saves_helper folder "${1:-}") || fail "$(exe_proton_saves_error "$output")"
  folder=$(jq -r .folder <<<"$output")
  config_update '.modules["exe-proton"].savesFolder = $folder' --arg folder "$folder"
  # The switch needs a chosen folder, so going back to none also turns it off.
  if [[ -n $folder ]]; then
    operation_notice normal "$(tool_text 'Carpeta de copias guardada.')"
  else
    config_update '.modules["exe-proton"].savesAuto = false'
    operation_notice normal "$(tool_text 'Copia automática desactivada.')"
  fi
}

# Runs once per shell start, from `gfa-tool apply`. It finishes here, so
# nothing stays in the background, and it never blocks the rest of the start.
exe_proton_startup() {
  local output
  proton_saves_on || return 0
  if ! output=$(exe_proton_saves_helper auto); then
    operation_notice critical "$(tool_text 'no se pudo crear la copia automática: %1' "$(exe_proton_saves_error "$output")")"
  fi
  return 0
}
