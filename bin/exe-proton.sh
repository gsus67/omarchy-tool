#!/bin/bash
# Package changes only. The caller records package ownership as the user.
set -euo pipefail
if ((EUID == 0)); then
  [[ ${BASH_SOURCE[0]} == /usr/local/lib/omarchy-tool/exe-proton.sh ]] || exit 1
  export PATH=/usr/bin:/usr/sbin
fi
helper_dir=${BASH_SOURCE[0]%/*}
# shellcheck source=bin/localize.sh
source "$helper_dir/localize.sh"
# shellcheck source=bin/system-package.sh
source "$helper_dir/system-package.sh"
case ${1:-} in
  install)
    (($# == 1)) || exit 1
    if ! distro_package_installed umu-launcher; then
      distro_require exe-proton
      if ! reason=$(distro_package_ready umu-launcher); then
        printf 'exe-proton: %s\n' "$(tool_text "$reason")" >&2
        exit 1
      fi
      "${distro_install[@]}" "$(distro_package_name umu-launcher)"
    fi
    ;;
  remove)
    [[ $# == 2 && $2 == --owned ]] || exit 1
    system_package_remove umu-launcher
    ;;
  *) exit 1 ;;
esac
