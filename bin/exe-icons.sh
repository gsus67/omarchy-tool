#!/bin/bash
# Install or remove the system thumbnailer and its package.
set -euo pipefail
if ((EUID == 0)); then
  [[ ${BASH_SOURCE[0]} == /usr/local/lib/omarchy-tool/exe-icons.sh ]] || exit 1
  export PATH=/usr/bin:/usr/sbin
  unset CDPATH
fi
helper_dir=${BASH_SOURCE[0]%/*}
# shellcheck source=bin/localize.sh
source "$helper_dir/localize.sh"
# shellcheck source=bin/system-package.sh
source "$helper_dir/system-package.sh"

bin_dir=/usr/local/bin
if ((EUID != 0)) && [[ -n ${OMARCHY_TOOL_EXE_BIN_DIR:-} ]]; then
  bin_dir=$OMARCHY_TOOL_EXE_BIN_DIR
fi
target="$bin_dir/omarchy-tool-exe-thumbnailer"
legacy="$bin_dir/exe-thumbnailer"

legacy_thumbnailer() {
  if ((EUID == 0)) && ! system_trusted "$legacy"; then return 1; fi
  [[ -f $legacy && ! -L $legacy ]] &&
    [[ $(sha256sum <"$legacy") == '49de5a98379929253901837d469d5ed2a172719b9df4d14b5aec9c647f8a201f  -' ]]
}

if ((EUID != 0)) && [[ ${1:-} == adoptable ]]; then
  legacy_thumbnailer && [[ -f ${2:-} ]] && grep -qxF -- "Exec=$legacy %i %o %s" "$2"
  exit
fi
if ((EUID != 0)) && [[ -z ${OMARCHY_TOOL_EXE_BIN_DIR:-} ]]; then
  printf 'exe-icons: %s\n' "$(tool_text 'se necesita permiso de administrador')" >&2
  exit 1
fi
if ((EUID == 0)); then
  # shellcheck source=bin/system-trust.sh
  source "$helper_dir/system-trust.sh"
  system_trusted_tree "${bin_dir%/*}"
  mkdir -p -- "$bin_dir"
  system_trusted_tree "$bin_dir"
fi

case ${1:-} in
  install)
    [[ $# == 1 || ( $# == 2 && $2 == --adopt ) ]] || exit 1
    if ! distro_package_installed icoutils; then
      distro_require exe-icons
      "${distro_install[@]}" "$(distro_package_name icoutils)"
    fi
    mkdir -p -- "$bin_dir"
    scratch=$(mktemp -d -- "$bin_dir/.omarchy-tool.XXXXXX")
    trap 'rm -rf -- "$scratch"' EXIT
    install -m 0755 -- "$helper_dir/exe-thumbnailer" "$scratch/thumbnailer"
    mv -fT -- "$scratch/thumbnailer" "$target"
    if [[ ${2:-} == --adopt ]] && legacy_thumbnailer; then
      rm -f -- "$legacy"
    fi
    ;;
  remove)
    [[ $# == 1 || ( $# == 2 && $2 == --owned ) ]] || exit 1
    rm -f -- "$target"
    if [[ ${2:-} == --owned ]]; then
      system_package_remove icoutils
    fi
    ;;
  *) exit 1 ;;
esac
