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
  # umu-launcher and this distribution's 32-bit libraries (none on Arch) in one
  # transaction; --libraries leaves umu-launcher out.
  install)
    [[ $# == 1 || ( $# == 2 && $2 == --libraries ) ]] || exit 1
    packages=()
    if (($# == 1)) && ! distro_package_installed umu-launcher; then
      distro_require exe-proton
      if ! reason=$(distro_package_ready umu-launcher); then
        printf 'exe-proton: %s\n' "$(tool_text "$reason")" >&2
        exit 1
      fi
      packages+=(umu-launcher)
    fi
    for library in "${distro_proton_libraries[@]}"; do
      "${distro_owned_query[@]}" "$library" >/dev/null 2>&1 || packages+=("$library")
    done
    if ((${#packages[@]} > 0)); then system_package_install "${packages[@]}"; fi
    ;;
  # --owned is umu-launcher; each library is named by --library=. Only this
  # distribution's list is ever removed, whatever the caller asks for.
  remove)
    (($# > 1)) || exit 1
    shift
    packages=()
    for flag in "$@"; do
      case $flag in
        --owned) packages+=(umu-launcher) ;;
        --library=*)
          for library in "${distro_proton_libraries[@]}"; do
            if [[ $library == "${flag#*=}" ]]; then packages+=("$library"); fi
          done
          ;;
        *) exit 1 ;;
      esac
    done
    if ((${#packages[@]} > 0)); then system_package_remove "${packages[@]}"; fi
    ;;
  *) exit 1 ;;
esac
