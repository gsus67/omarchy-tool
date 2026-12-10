# shellcheck shell=bash
# Sourced by tests/run.sh after tests/platform.sh (it uses arch_run). Checks
# the file tree the build script and PKGBUILD hand to makepkg.
# Check expressions expand through eval, so their variables look unused.
# shellcheck disable=SC2016,SC2034,SC2154

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  printf '%s\n' 'Run this test with bash tests/run.sh.' >&2
  exit 1
fi

pkgbuild_bin="$work/pkgbuild-bin"
mkdir -p -- "$pkgbuild_bin"
# Reproduce makepkg's local source link and run the real package() under fakeroot.
cat >"$pkgbuild_bin/makepkg" <<'FAKE'
#!/bin/bash
set -euo pipefail
umask 022
source ./PKGBUILD
archive=omarchy-tool-source.tar
if [[ ${#source[@]} != 1 || ${source[0]} != "$archive" ||
      ${#noextract[@]} != 1 || ${noextract[0]} != "$archive" ||
      ${#sha256sums[@]} != 1 || ${sha256sums[0]} != SKIP ]]; then
  printf 'PKGBUILD must declare the local archive, noextract and its SKIP checksum\n' >&2
  exit 1
fi
[[ -f $archive ]]
if [[ ${1:-} == --test-failure ]]; then exit 42; fi

mkdir -p -- "$srcdir" "$pkgdir"
ln -s -- "$PWD/$archive" "$srcdir/$archive"
# Symlinks have no meaningful write permission, but still need root ownership.
LC_ALL=C tar --numeric-owner -tvf "$archive" | awk '
  $2 != "0/0" || ($1 !~ /^l/ && (substr($1, 6, 1) == "w" || substr($1, 9, 1) == "w"))
  END { if (!NR) exit 1 }
' >"$srcdir/unsafe-archive-members"
fakeroot -- bash -euo pipefail -c '
  source "$1"
  cd -- "$srcdir"
  package
  find "$pkgdir" \( ! -uid 0 -o ! -gid 0 -o \( ! -type l -perm /022 \) \) \
    -printf "%U:%G %m %P\n"
' _ "$PWD/PKGBUILD" >"$srcdir/unsafe-package-members"
FAKE
chmod 700 -- "$pkgbuild_bin/makepkg"
package_source="$pkgtree/packaging/omarchy-tool-source.tar"
chmod 0777 -- "$pkgtree/modules"
chmod 0666 -- "$pkgtree/modules/WindowsDisks.qml"
for package_umask in 000 077; do
  pkgroot="$work/pkg root/$package_umask"
  pkgshare="$pkgroot/usr/share/omarchy-tool"
  pkg_sources="$work/pkg sources/$package_umask"
  check "package: the build script and PKGBUILD stage the checkout with umask $package_umask" \
    '(umask "$package_umask"; PATH="$pkgbuild_bin:$PATH" srcdir="$pkg_sources" pkgdir="$pkgroot" bash "$pkgtree/packaging/build.sh") && [[ -f $pkgshare/.packaged ]]'
  check "package: archive members are root-owned and protected with umask $package_umask" \
    'diff -u /dev/null "$pkg_sources/unsafe-archive-members"'
  check "package: extracted tree is root-owned and protected with umask $package_umask" \
    'diff -u /dev/null "$pkg_sources/unsafe-package-members"'
  check "package: build removes the source archive with umask $package_umask" \
    '[[ ! -e $package_source && ! -L $package_source ]]'
done
check "package: build removes the source archive on makepkg failure" \
  '(rc=0; PATH="$pkgbuild_bin:$PATH" bash "$pkgtree/packaging/build.sh" --test-failure || rc=$?; [[ $rc == 42 && ! -e $package_source && ! -L $package_source ]])'
check "package: staged files are readable and directories traversable with umask 077" \
  '[[ -z $(find "$pkgroot/usr" \( -type f ! -perm -044 -o -type d ! -perm -055 \) -print -quit) ]]'
chmod 0700 -- "$pkgtree/modules" "$pkgtree/bin/gfa-tool"
chmod 0600 -- "$pkgtree/modules/WindowsDisks.qml"
private_pkg="$work/private-package"
check "package: private source modes become readable and keep executability" \
  '(umask 077; bash "$repo/packaging/stage.sh" "$private_pkg" "$pkgtree") && private_share="$private_pkg/usr/share/omarchy-tool" && [[ $(stat -c %a "$private_share/modules") == 755 && $(stat -c %a "$private_share/modules/WindowsDisks.qml") == 644 && $(stat -c %a "$private_share/bin/gfa-tool") == 755 ]]'
check "package: Commons and Ui are real folders in the tree" \
  '[[ -d $pkgshare/Commons && ! -L $pkgshare/Commons && -f $pkgshare/Commons/qmldir && -d $pkgshare/Ui && ! -L $pkgshare/Ui && -f $pkgshare/Ui/qmldir ]]'
check "package: stages the dispatcher, installer and shared validation" \
  '[[ -f $pkgshare/bin/root/root.sh && -f $pkgshare/bin/root/install.sh && -f $pkgshare/bin/root/files.sh && -f $pkgshare/bin/system-helpers.sh && -f $pkgshare/bin/system-trust.sh && -f $pkgshare/bin/system-package.sh && -f $pkgshare/bin/share-paths.sh && -f $pkgshare/bin/localize.sh ]]'
check "package: no symlink inside the packaged tree" \
  '[[ -z $(find "$pkgshare" -type l -print -quit) ]]'
check "package: no tests, CI, docs or packaging in the tree" \
  '[[ ! -e $pkgshare/tests && ! -e $pkgshare/.github && ! -e $pkgshare/docs && ! -e $pkgshare/packaging && ! -e $pkgshare/README.md && ! -e $pkgshare/.git ]]'
check "package: nothing in the tree is writable by group or others" \
  '[[ -z $(find "$pkgroot" -perm /022 ! -type l -print -quit) ]]'
check "package: commands on PATH lead into the tree" \
  '[[ $(readlink -f "$pkgroot/usr/bin/gfa-tool") == "$pkgshare/bin/gfa-tool" && $(readlink -f "$pkgroot/usr/bin/gfa-tool-app") == "$pkgshare/bin/gfa-tool-app" ]]'
check "package: the old command names stay on PATH as aliases until v0.1.0" \
  '[[ $(readlink -f "$pkgroot/usr/bin/omarchy-tool") == "$pkgshare/bin/omarchy-tool" && $(readlink -f "$pkgroot/usr/bin/omarchy-tool-app") == "$pkgshare/bin/omarchy-tool-app" ]] && arch_run "$pkgroot/usr/bin/omarchy-tool" status | jq -e ".platform.install == \"package\"" >/dev/null'
check "package: desktop entry and license are installed" \
  '[[ $(stat -c %a "$pkgroot/usr/share/applications/gfa-tool.desktop") == 644 && ! -e $pkgroot/usr/share/applications/omarchy-tool.desktop && -f $pkgroot/usr/share/licenses/omarchy-tool/LICENSE ]]'
check "package: includes the Windows desktop icon" \
  'cmp -- "$repo/windows/omarchy-tool-windows.svg" "$pkgshare/windows/omarchy-tool-windows.svg"'
check "package: status through /usr/bin says package" \
  'arch_run "$pkgroot/usr/bin/gfa-tool" status | jq -e ".platform == {omarchy: false, install: \"package\", compositor: \"hyprland\", distro: \"arch\", distroName: \"Arch Linux\", distroNotice: \"\"}" >/dev/null'

if [[ -x /usr/bin/quickshell ]]; then
pkg_log="$work/package-load.log"
QT_QPA_PLATFORM=minimal QT_QPA_PLATFORMTHEME="" QT_STYLE_OVERRIDE=Fusion \
  OMARCHY_TOOL_QUICKSHELL=/usr/bin/quickshell \
  timeout 3 "$pkgroot/usr/bin/gfa-tool-app" >"$pkg_log" 2>&1 || :
check "package: Quickshell loads the packaged tree" \
  'grep -q "Configuration Loaded" "$pkg_log" && ! grep -Eq "Failed to load configuration|caused by @" "$pkg_log"'
else
  echo "skip - packaged Quickshell configuration: quickshell is not installed"
fi

desktop="$repo/packaging/gfa-tool.desktop"
check "package: desktop entry runs the launcher from PATH" \
  'grep -qx "Exec=gfa-tool-app" "$desktop" && grep -qx "Name=GFA Tool" "$desktop" && grep -qx "Type=Application" "$desktop" && grep -qx "Icon=preferences-system" "$desktop" && grep -qx "Terminal=false" "$desktop" && grep -qx "Categories=System;Utility;" "$desktop"'
if command -v desktop-file-validate >/dev/null 2>&1; then
  check "package: desktop entry validates" 'desktop-file-validate "$desktop"'
else
  echo "skip - desktop-file-validate is not installed"
fi
pkgbuild_ver=$(bash -c 'source "$1" && printf "%s" "$pkgver"' _ "$repo/packaging/PKGBUILD" 2>/dev/null)
check "package: PKGBUILD version follows the manifest" \
  '[[ -n $pkgbuild_ver && $pkgbuild_ver == $(jq -r .version "$repo/manifest.json") ]]'
check "package: PKGBUILD declares what the tool needs" \
  'bash -c '\''source "$1" && [[ $arch == any ]] || exit 1
    for dep in quickshell jq polkit hyprland hyprpolkitagent glib2 chromium nautilus nautilus-python gtk4 libadwaita xdg-utils libnotify pacman-contrib gnome-keyring libsecret; do
      [[ " ${depends[*]} " == *" $dep "* ]] || exit 1
    done'\'' _ "$repo/packaging/PKGBUILD"'
check "package: ships Windows VM helpers, page and optional packages" \
  '[[ -f $pkgshare/bin/windows-vm.sh && -f $pkgshare/bin/windows-vm-rdp-session.py && -f $pkgshare/modules/WindowsVm.qml ]] && bash -c '\''source "$1" && [[ "${optdepends[*]}" == *"docker:"* && "${optdepends[*]}" == *"docker-compose:"* && "${optdepends[*]}" == *"nftables:"* && "${optdepends[*]}" == *"freerdp:"* && "${optdepends[*]}" != *"libsecret:"* && "${optdepends[*]}" != *"gnome-keyring:"* ]]'\'' _ "$repo/packaging/PKGBUILD"'
check "package: packaging files parse" \
  'bash -n "$repo/packaging/PKGBUILD" && bash -n "$repo/packaging/omarchy-tool.install" && bash -n "$repo/packaging/build.sh" && bash -n "$repo/packaging/stage.sh"'
for readme in README.md README.es.md; do
  check "docs: $readme explains the PKGBUILD install and the window shortcut" \
    "grep -q 'packaging/PKGBUILD' \"\$repo/$readme\" && grep -q 'gfa-tool-app toggle' \"\$repo/$readme\" && grep -q 'gfa-tool uninstall' \"\$repo/$readme\""
  check "docs: $readme documents the version, the session service and cloning the default branch" \
    'grep -Fq -- "**$pkgbuild_ver**" "$repo/$readme" && grep -Fxq -- "git clone https://github.com/gsus67/gfa-tool.git" "$repo/$readme" && grep -Fq -- "systemctl --user start gfa-tool-session.service" "$repo/$readme"'
done
check "docs: the manifest describes both systems" \
  'jq -e ".description | test(\"Arch Linux \\\\(Hyprland\\\\)\")" "$repo/manifest.json" >/dev/null'
check "package: installs the session service for Hyprland graphical logins" \
  'unit="$pkgroot/usr/lib/systemd/user/gfa-tool-session.service"; [[ $(readlink "${unit%/*}/graphical-session.target.wants/${unit##*/}") == ../gfa-tool-session.service ]] && [[ ! -e $pkgroot/usr/lib/systemd/user/omarchy-tool-session.service ]] && grep -qx "ExecStart=/usr/bin/gfa-tool session" "$unit" && grep -qx "ConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE" "$unit" && grep -qx "After=wayland-session-waitenv.service" "$unit"'
cat >"$pkgbuild_bin/systemctl" <<'FAKE'
#!/bin/bash
printf '%s\n' "$*" >"$PKG_SESSION_LOG"
FAKE
chmod 700 -- "$pkgbuild_bin/systemctl"
check "package: opening in the current Hyprland session starts the user service" \
  'PATH="$pkgbuild_bin:$PATH" PKG_SESSION_LOG="$work/pkg-session" HYPRLAND_INSTANCE_SIGNATURE=hypr-test OMARCHY_TOOL_QUICKSHELL=/usr/bin/true "$pkgroot/usr/bin/gfa-tool-app" && grep -qx -- "--user start --no-block gfa-tool-session.service" "$work/pkg-session"'

# Run the pacman scriptlet, replacing commands that could touch the host.
# The removing user's custom XDG, other homes, and checkouts are unknowable
# to pacman, so removing the package must never delete their shared artifacts.
check "package: post_remove delegates shared cleanup to the owning user" \
  'bash -c '\''set -e; rm() { echo deleted >&2; return 99; }; udevadm() { echo reloaded >&2; return 99; }; source "$1"; post_remove'\'' _ "$repo/packaging/omarchy-tool.install" >"$work/post-remove.out" 2>"$work/post-remove.err" && [[ ! -s $work/post-remove.err ]] && grep -q XDG_DATA_HOME "$work/post-remove.out"'
