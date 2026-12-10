#!/bin/bash
# Shared disable/uninstall cleanup; lives outside the plugin for removal.
set -euo pipefail
((EUID != 0)) || exit 1
helper_dir=${1:-${BASH_SOURCE[0]%/*}}
TOOL_DIR=${2:-}
library_dir=${TOOL_DIR:+$TOOL_DIR/bin}
library_dir=${library_dir:-${helper_dir%/*}}
# Stop the whole preparation process group before removing its files/package.
if [[ -f $helper_dir/queued ]]; then
  if ! loaded=$(systemctl --user show omarchy-tool-exe-proton-prepare.service --property=LoadState --value); then
    [[ $loaded == not-found ]] || exit 1
  fi
  if [[ $loaded != not-found ]]; then
    systemctl --user stop omarchy-tool-exe-proton-prepare.service
  fi
fi
# The packages the module installed: umu-launcher, and one file per library.
owned=()
if [[ -f $helper_dir/umu-installed && ! -L $helper_dir/umu-installed ]]; then owned+=(--owned); fi
for library in "$helper_dir"/libraries/*; do
  if [[ -f $library && ! -L $library ]]; then owned+=("--library=${library##*/}"); fi
done
if ((${#owned[@]} > 0)); then
  # shellcheck source=/dev/null
  source "$library_dir/i18n.sh"
  # shellcheck source=/dev/null
  source "$library_dir/privileged.sh"
  # shellcheck source=/dev/null
  source "$library_dir/system-trust.sh"
  # shellcheck source=/dev/null
  source "$library_dir/system-helpers.sh"
  system_run proton-package remove "${owned[@]}"
fi
# The umu-launcher zipapp: its folder, and the umu-run the record names unless
# someone replaced it. bin/modules/exe-proton.sh writes that mark.
if [[ -f $helper_dir/umu-zipapp && ! -L $helper_dir/umu-zipapp ]]; then
  IFS= read -r wrapper <"$helper_dir/umu-zipapp" || wrapper=''
  if [[ $wrapper == /*/umu-run && -f $wrapper && ! -L $wrapper ]] &&
    grep -qxF '# Added by gfa-tool: runs its own copy of umu-launcher.' -- "$wrapper"; then
    rm -f -- "$wrapper"
  fi
  rm -rf -- "${helper_dir%/*}/umu"
fi
if [[ -e $helper_dir/defaults.json ]]; then
  python3 "$helper_dir/mime.py" remove "$helper_dir"
fi
if [[ -f $helper_dir/downloaded && -f $helper_dir/compat-dirs ]]; then
  while IFS= read -r version; do
    name=${version##*/}
    [[ $name == GE-Proton* && $name != *$'\n'* ]] || continue
    # Only a direct child of the directories recorded before preparation.
    if grep -qxF -- "${version%/*}" "$helper_dir/compat-dirs"; then
      rm -rf -- "$version"
    fi
  done <"$helper_dir/downloaded"
fi
rm -f -- "${OMARCHY_TOOL_APPLICATIONS_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/applications}/omarchy-tool-run-exe.desktop"
rm -rf -- "$helper_dir"
