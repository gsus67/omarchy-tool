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
    if ! pacman -Q umu-launcher >/dev/null 2>&1; then
      if ! pacman-conf --repo-list | grep -qxF multilib; then
        printf 'exe-proton: %s\n' "$(tool_text 'El repositorio multilib no está habilitado. Habilítalo antes de activar este módulo.')" >&2
        exit 1
      fi
      pacman -S --needed --noconfirm umu-launcher
    fi
    ;;
  remove)
    [[ $# == 2 && $2 == --owned ]] || exit 1
    system_package_remove umu-launcher
    ;;
  *) exit 1 ;;
esac
