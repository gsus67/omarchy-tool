# shellcheck shell=bash
# Installation code runs from the verified package or as one complete stdin
# script. The stdin installer handles file bytes as data until publication.
# The caller provides system_sources and, for stdin, bundle_bytes and bundle_hashes.
# shellcheck disable=SC2154

root_publish() {
  local sys=$1 stage=$2
  /usr/bin/chmod 0755 -- "$stage" || return
  # Linux rename exchange keeps either complete tree at the fixed pathname
  # even if the installer is interrupted. Never fall back to copying.
  if [[ -e $sys || -L $sys ]]; then
    system_trusted_tree "$sys" || return 1
    /usr/bin/mv --exchange --no-copy -T -- "$stage" "$sys"
  else
    /usr/bin/mv --no-copy -T -- "$stage" "$sys"
  fi
}

root_install_tree() (
  set -euo pipefail
  local sys=$1 source=$2 version=$3 scratch file name
  umask 022
  scratch=$(/usr/bin/mktemp -d -- "${sys%/*}/.omarchy-tool.XXXXXX") || return
  trap '/usr/bin/rm -rf -- "$scratch"' EXIT
  /usr/bin/mkdir -- "$scratch/new" || return
  for file in "${system_sources[@]}"; do
    name=${file##*/}
    if [[ -n $source ]]; then
      /usr/bin/install -m 0644 -- "$source/$file" "$scratch/new/$name" || return
    else
      printf '%s' "${bundle_bytes[$name]}" | /usr/bin/base64 -d >"$scratch/new/$name" || return
    fi
  done
  (
    cd -- "$scratch/new" || exit 1
    if [[ -z $source ]]; then
      printf '%s\n' "$bundle_hashes" | /usr/bin/sha256sum --check --strict --status || exit 1
    fi
    printf '%s\n' "$version"
    for file in "${system_sources[@]}"; do
      /usr/bin/sha256sum -- "${file##*/}" || exit 1
    done
  ) >"$scratch/new/SOURCE" || return
  root_publish "$sys" "$scratch/new"
)

root_from_stdin() {
  [[ ${1:-} == install && ${bundle_version:-} =~ ^[a-zA-Z0-9._+-]+$ ]] || return 1
  shift
  local sys
  sys=$(system_directory) || return
  if ((EUID != 0)) && [[ -v OMARCHY_TOOL_PRIV && -n ${OMARCHY_TOOL_SYSTEM_DIR:-} ]]; then
    /usr/bin/mkdir -p -- "${sys%/*}" || return
  fi
  system_trusted_tree "${sys%/*}" || return 1
  # Keep installers and actions from exchanging/removing the active tree
  # while another root process is opening helpers from it.
  (
    system_lock "$sys" || {
      printf 'omarchy-tool: Could not lock the protected system helpers.\n' >&2
      exit 1
    }
    root_install_tree "$sys" '' "$bundle_version"
  ) || return
  exec /usr/bin/bash "$sys/root.sh" "$@"
}
