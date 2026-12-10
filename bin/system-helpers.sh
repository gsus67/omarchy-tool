# shellcheck shell=bash
# User-side selection and transport of the protected helpers.
system_tree_trusted() {
  local tree=$1 path
  if [[ $tree != /usr/share/omarchy-tool ]]; then
    ((EUID != 0)) && [[ -v OMARCHY_TOOL_PRIV && ${OMARCHY_TOOL_TRUSTED_UID:-} == "$EUID" ]] || return 1
  fi
  for path in "$tree/.packaged" "$tree/manifest.json" "${system_sources[@]/#/$tree/}"; do
    system_trusted_tree "${path%/*}" && [[ -f $path ]] && system_trusted "$path" || return 1
  done
}

system_hashes() (
  local tree=$1 file
  cd -- "$tree" || exit 1
  for file in "${system_sources[@]}"; do
    sha256sum -- "$file" || exit 1
  done | sed 's|  .*/|  |'
)

system_current() {
  system_hashes "$1" | cmp -s - <(tail -n +2 -- "$2/SOURCE")
}

system_version() {
  jq -er '.version | strings | select(test("^[a-zA-Z0-9._+-]+$"))' "$TOOL_DIR/manifest.json"
}

system_bundle() {
  local tree=$1 version=$2 source name bytes hash hashes='' installer
  local -A snapshot=()
  for source in "${system_sources[@]}"; do
    name=${source##*/}
    bytes=$(base64 -w0 -- "$tree/$source") || return 1
    hash=$(printf '%s' "$bytes" | base64 -d | sha256sum) || return 1
    snapshot[$name]=$bytes
    hashes+="${hash%% *}  $name"$'\n'
  done
  # Use the same bytes for the installer and its persisted fingerprint.
  installer=$(printf '%s' "${snapshot[install.sh]}" | base64 -d) || return
  printf 'omarchy_tool_bundle() {\n  set -euo pipefail\n'
  printf '  if ((EUID == 0)); then export PATH=/usr/bin:/usr/sbin; unset CDPATH BASH_ENV ENV; fi\n'
  printf '  local bundle_version=%q bundle_hashes=%q\n  local -A bundle_bytes=()\n' "$version" "${hashes%$'\n'}"
  for name in "${!snapshot[@]}"; do
    printf '  bundle_bytes[%s]=%q\n' "$name" "${snapshot[$name]}"
  done
  printf '%s' "${snapshot[system-trust.sh]}" | base64 -d || return
  printf '\nsystem_sources=('
  printf ' %q' "${system_sources[@]}"
  printf ' )\n%s\nroot_from_stdin "$@"\n}\nomarchy_tool_bundle "$@"\n' "$installer"
}

system_error() {
  PRIVILEGED_ERROR=$1
  if ! declare -F fail >/dev/null; then
    printf 'gfa-tool: %s\n' "$(tool_text "$PRIVILEGED_ERROR")" >&2
  fi
  return 1
}

system_use_installed() {
  local sys
  sys=$(system_directory) || return
  system_trusted_tree "$sys" && [[ -f $sys/root.sh && -f $sys/SOURCE ]] &&
    system_trusted "$sys/root.sh" && system_trusted "$sys/SOURCE"
}

system_package_owned() {
  [[ -f $1 && ! -L $1 ]]
}

system_mark_package() (
  local marker=$1 scratch
  umask 077
  scratch=$(mktemp -d -- "${marker%/*}/.package.XXXXXX") || exit 1
  trap 'rm -rf -- "$scratch"' EXIT
  : >"$scratch/owned" || exit 1
  mv -fT -- "$scratch/owned" "$marker"
)

# system_install_reports <marker> <package> [<marker> <package>]...: passes a
# helper's output on and marks each package as owned when the helper reports it.
# It outlives a signal or a closed stdout, so a package already installed is
# never left unrecorded.
system_install_reports() {
  local line failed=0
  local -A markers=()
  trap '' HUP INT TERM PIPE
  while (($# > 1)); do
    markers["$DISTRO_INSTALLED_REPORT $2"]=$1
    shift 2
  done
  while IFS= read -r line || [[ -n $line ]]; do
    if [[ -n $line && -n ${markers["$line"]:-} ]]; then
      system_mark_package "${markers["$line"]}" || failed=1
    else
      printf '%s\n' "$line" 2>/dev/null || :
    fi
  done
  return "$failed"
}

# system_run_install <marker> <package> [<marker> <package>]... -- <action>
# [arguments]: system_run for an action that may install those packages. Only
# the helper's own report creates a marker: the package being there afterwards
# does not say who installed it. system_run stays in this shell because it sets
# PRIVILEGED_ERROR.
system_run_install() {
  local out reader status=0
  local -a owned=()
  while [[ $1 != -- ]]; do
    owned+=("$1" "$2")
    shift 2
  done
  shift
  exec {out}> >(system_install_reports "${owned[@]}")
  reader=$!
  system_run "$@" >&"$out" || status=$?
  exec {out}>&-
  if ! wait "$reader" && ((status == 0)); then status=1; fi
  return "$status"
}

# Bootstrap separately so the action retains the caller's stdin.
system_feed() {
  local sys version expected installed
  sys=$(system_directory) || return
  # shellcheck source=bin/root/files.sh
  source "$TOOL_DIR/bin/root/files.sh"
  version=$(system_version) || return
  expected=$({ printf '%s\n' "$version"; system_hashes "$TOOL_DIR"; } | sha256sum) || return
  if ! system_use_installed || ! installed=$(sha256sum <"$sys/SOURCE") || [[ $installed != "$expected" ]]; then
    system_run refresh </dev/null >&2 || return
  fi
  # The tree may have changed while waiting for authorization or the root lock.
  privileged_feed /usr/bin/bash "$sys/root.sh" --source-sha256 "${expected%% *}" "$@"
}

system_run() {
  local action=$1 sys version installed_version bundle
  shift
  sys=$(system_directory) || return
  if [[ $action == uninstall || -z ${TOOL_DIR:-} ]]; then
    system_use_installed || {
      system_error 'Los ayudantes protegidos aún no están instalados. Reinstala GFA Tool, ejecuta gfa-tool system-helpers reinstall y vuelve a desinstalar. Las carpetas compartidas de Windows pueden seguir activas.'
      return
    }
    privileged /usr/bin/bash "$sys/root.sh" "$action" "$@"
    return
  fi

  # shellcheck source=bin/root/files.sh
  source "$TOOL_DIR/bin/root/files.sh"
  if [[ -e $TOOL_DIR/.packaged || -L $TOOL_DIR/.packaged ]]; then
    system_tree_trusted "$TOOL_DIR" || {
      system_error 'El árbol del paquete no tiene propietario o permisos seguros.'
      return
    }
    # Prefer the packaged tree when taking over from a plugin of the same
    # version. A matching protected installation already has the same bytes.
    if [[ $action == refresh ]]; then
      privileged /usr/bin/bash "$TOOL_DIR/bin/root/root.sh" reinstall
    elif [[ $action != reinstall ]] && system_use_installed && system_current "$TOOL_DIR" "$sys"; then
      privileged /usr/bin/bash "$sys/root.sh" "$action" "$@"
    else
      privileged /usr/bin/bash "$TOOL_DIR/bin/root/root.sh" "$action" "$@"
    fi
    return
  fi

  version=$(system_version) || return
  if [[ $action != reinstall && ( -e $sys || -L $sys ) ]]; then
    system_use_installed || {
      system_error 'Los ayudantes protegidos tienen propietario o permisos inseguros.'
      return
    }
    IFS= read -r installed_version <"$sys/SOURCE" || return
    if [[ $version == "$installed_version" ]]; then
      system_current "$TOOL_DIR" "$sys" || {
        system_error 'Los ayudantes cambiaron sin cambiar de versión. Para reinstalarlos manualmente, ejecuta gfa-tool system-helpers reinstall.'
        return
      }
      [[ $action != refresh ]] || return 0
      privileged /usr/bin/bash "$sys/root.sh" "$action" "$@"
      return
    fi
  fi
  [[ $action != refresh ]] || action=reinstall
  bundle=$(system_bundle "$TOOL_DIR" "$version") || return
  privileged_feed /usr/bin/bash -s -- install "$action" "$@" <<<"$bundle"
}
