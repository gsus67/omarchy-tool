#!/bin/bash
# Lays out the system package of omarchy-tool under <destdir> for build.sh
# to archive and PKGBUILD's package() to unpack.
#
#   stage.sh <destdir> <checkout>
#
#   usr/share/omarchy-tool/            what runs (no tests, CI, docs, packaging)
#   usr/bin/omarchy-tool{,-app}        links into it; both resolve their tree
#                                      through readlink -f, so TOOL_DIR stays
#   usr/share/applications/omarchy-tool.desktop
#   usr/share/licenses/omarchy-tool/LICENSE
set -euo pipefail

if (($# != 2)); then
  printf 'usage: %s <destdir> <checkout>\n' "${0##*/}" >&2
  exit 2
fi
dest=$1
src=$2
[[ -f $src/manifest.json && -f $src/bin/omarchy-tool ]] || {
  printf 'stage.sh: %s is not an omarchy-tool tree\n' "$src" >&2
  exit 1
}

umask 022
share="$dest/usr/share/omarchy-tool"
mkdir -p -- "$share" "$dest/usr/bin"

# Copy only runtime files. The checkout may also contain local build output.
for entry in Commons Ui app bin i18n modules nautilus windows ToolPanel.qml manifest.json shell.qml; do
  link=$(find "$src/$entry" -type l -print -quit) || exit 1
  if [[ -n $link ]]; then
    printf 'stage.sh: runtime path contains a symbolic link: %s\n' "$entry" >&2
    exit 1
  fi
  cp -a --no-preserve=ownership -- "$src/$entry" "$share/"
done
: >"$share/.packaged"
# Normalize the source modes while preserving executable files.
chmod -R u=rwX,go=rX -- "$share"

ln -sfn -- ../share/omarchy-tool/bin/omarchy-tool "$dest/usr/bin/omarchy-tool"
ln -sfn -- ../share/omarchy-tool/bin/omarchy-tool-app "$dest/usr/bin/omarchy-tool-app"
install -Dm0644 -- "$src/packaging/omarchy-tool.desktop" "$dest/usr/share/applications/omarchy-tool.desktop"
install -Dm0644 -- "$src/LICENSE" "$dest/usr/share/licenses/omarchy-tool/LICENSE"
units="$dest/usr/lib/systemd/user"
install -Dm0644 -- "$src/packaging/omarchy-tool-session.service" "$units/omarchy-tool-session.service"
mkdir -p -- "$units/graphical-session.target.wants"
ln -sfn -- ../omarchy-tool-session.service "$units/graphical-session.target.wants/omarchy-tool-session.service"
