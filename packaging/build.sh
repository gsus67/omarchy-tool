#!/bin/bash
# Stage the current checkout as a local source for makepkg.
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
# makepkg looks for this fixed source name in the packaging directory.
exec {build_lock}<.
flock --exclusive "$build_lock"
umask 022
archive=omarchy-tool-source.tar
work=
trap 'rm -f -- "$archive"; if [[ -n $work ]]; then rm -rf -- "$work"; fi' EXIT
work=$(mktemp -d -- .build.XXXXXXXX)

bash ./stage.sh "$work/tree" ..
tar --owner=0 --group=0 --numeric-owner -cf "$work/$archive" -C "$work/tree" usr
mv -fT -- "$work/$archive" "$archive"
makepkg "$@"
