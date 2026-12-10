# shellcheck shell=bash
# Sourced by tests/run.sh after tests/distro.sh and tests/exe-proton.sh: the
# .exe icons and Proton modules on Fedora. dnf and rpm are fakes that keep the
# installed packages as files; pacman only logs that it was called. Config,
# state, helpers and MIME defaults are this file's own.
# Test expressions expand through check's eval with the harness variables.
# shellcheck disable=SC2016,SC2034,SC2154
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  printf '%s\n' 'Run this test with bash tests/run.sh.' >&2
  exit 1
fi

ef_dir="$work/exe-fedora"
ef_log="$ef_dir/packages.log"
ef_priv="$ef_dir/priv.log"
ef_pkgs="$ef_dir/installed"
ef_state="$ef_dir/state"
ef_proton_entry="$ef_dir/applications/omarchy-tool-run-exe.desktop"
ef_icons_bin="$ef_dir/system-bin/omarchy-tool-exe-thumbnailer"
mkdir -p "$ef_dir/bin" "$ef_pkgs" "$ef_dir/xdg-config" "$ef_dir/hypr" "$ef_dir/system-bin"
# A GE-Proton that is already there: no preparation, so no systemd.
mkdir -p "$ef_dir/umu/umu/compatibilitytools/GE-Proton-existing"
cp -- "$work/shell.json" "$ef_dir/shell.json"
printf '%s\n' '[Default Applications]' 'application/x-msi=old-msi.desktop;' >"$ef_dir/xdg-config/mimeapps.list"
: >"$ef_log"
: >"$ef_priv"

# EF_DNF: missing (no repository has the package), offline (dnf cannot read
# the repositories) or conflict (it is there but does not install). In race and
# locked another process installs it first: dnf finds nothing to do, or fails.
cat >"$ef_dir/bin/dnf" <<'FAKE'
#!/bin/bash
printf 'dnf %s\n' "$*" >>"${EF_LOG:?}"
package=${*: -1}
case "$*" in
  'install -y umu-launcher' | 'install -y icoutils')
    case ${EF_DNF:-} in
      '' | race | locked) touch -- "${EF_PKGS:?}/$package" ;;
    esac
    case ${EF_DNF:-} in
      '') ;;
      race) printf 'Package "%s-1.0-1.fc41.x86_64" is already installed.\n\nNothing to do.\n' "$package" ;;
      *) printf 'dnf: %s\n' "$EF_DNF" >&2; exit 1 ;;
    esac ;;
  '-q repoquery umu-launcher' | '-q repoquery icoutils')
    case ${EF_DNF:-} in
      missing) ;;
      offline) exit 1 ;;
      *) printf '%s-0:1.0-1.fc41.x86_64\n' "$package" ;;
    esac ;;
  *) exit 77 ;;
esac
FAKE
# EF_RPM: required (another package needs it), fatal, or query (rpm -q itself
# fails, which does not mean the package is absent).
cat >"$ef_dir/bin/rpm" <<'FAKE'
#!/bin/bash
package=${*: -1}
case "$*" in
  "-q --quiet $package" | "-q --quiet --whatprovides $package")
    if [[ ${EF_RPM:-} == query ]]; then printf 'error: rpmdb is locked\n' >&2; exit 2; fi
    [[ -e ${EF_PKGS:?}/$package ]] ;;
  "-e $package")
    printf 'rpm %s\n' "$*" >>"${EF_LOG:?}"
    case ${EF_RPM:-} in
      required) printf 'error: Failed dependencies:\n\t%s is needed by (installed) example-1.0.x86_64\n' "$package" >&2; exit 1 ;;
      fatal) printf 'error: can not open Packages database\n' >&2; exit 1 ;;
    esac
    rm -- "${EF_PKGS:?}/$package" ;;
  *) exit 77 ;;
esac
FAKE
# The umu-launcher zipapp, never from the network. EF_UMU: offline (the download
# fails), hash (the real checksum of the fixture, which is not the expected
# one), link (umu-run is a link inside the archive) or empty (it has no umu-run).
cat >"$ef_dir/bin/curl" <<'FAKE'
#!/bin/bash
printf '%s\n' "${*: -1}" >>"${EF_LOG%/*}/curl.log"
[[ " $* " == *' --proto =https '* && " $* " == *' --fail '* ]] || exit 77
[[ ${EF_UMU:-} != offline ]] || exit 6
while (($#)); do
  if [[ $1 == --output ]]; then output=$2; fi
  shift
done
[[ $(stat -c %a -- "${output%/*}") == 700 ]] || exit 77
case ${EF_UMU:-} in link | empty) fixture=$EF_UMU ;; *) fixture=good ;; esac
exec cp -- "${EF_LOG%/*}/zipapp/$fixture.tar" "$output"
FAKE
cat >"$ef_dir/bin/sha256sum" <<'FAKE'
#!/bin/bash
if [[ ${*: -1} == */umu.tar && ${EF_UMU:-} != hash ]]; then
  printf '%s  %s\n' eb590691841f7fad3fc3ad8fd5db4ccb87849fe7948e62b28ece7a4ee48cc851 "${*: -1}"
else
  exec /usr/bin/sha256sum "$@"
fi
FAKE
mkdir -p "$ef_dir/zipapp/good/umu" "$ef_dir/zipapp/link/umu" "$ef_dir/zipapp/empty/umu"
printf '#!/bin/bash\nprintf "zipapp: %%s\\n" "$*"\n' >"$ef_dir/zipapp/good/umu/umu-run"
ln -s -- "$ef_dir/shell.json" "$ef_dir/zipapp/link/umu/umu-run"
: >"$ef_dir/zipapp/empty/umu/README"
for ef_fixture in good link empty; do
  tar -cf "$ef_dir/zipapp/$ef_fixture.tar" -C "$ef_dir/zipapp/$ef_fixture" umu
done
: >"$ef_dir/curl.log"
for ef_command in pacman pacman-conf; do
  printf '#!/bin/bash\nprintf "%s\\n" >>"${EF_LOG:?}"\nexit 77\n' "$ef_command" >"$ef_dir/bin/$ef_command"
done
chmod 700 -- "$ef_dir/bin/"*

ef() {
  env PATH="$ef_dir/bin:$PATH" EF_LOG="$ef_log" EF_PKGS="$ef_pkgs" \
    OMARCHY_TOOL_OS_RELEASE="$distro_dir/fedora" OMARCHY_TOOL_TEST_PRIV_LOG="$ef_priv" \
    OMARCHY_TOOL_CONFIG_DIR="$ef_dir/config" OMARCHY_TOOL_STATE_DIR="$ef_state" \
    OMARCHY_TOOL_SYSTEM_DIR="$ef_dir/system" OMARCHY_TOOL_EXE_BIN_DIR="$ef_dir/system-bin" \
    OMARCHY_TOOL_APPLICATIONS_DIR="$ef_dir/applications" OMARCHY_TOOL_THUMBNAILERS_DIR="$ef_dir/thumbnailers" \
    OMARCHY_TOOL_HYPR_DIR="$ef_dir/hypr" OMARCHY_TOOL_MENU_FILE="$ef_dir/menu.jsonc" \
    OMARCHY_TOOL_SHELL_JSON="$ef_dir/shell.json" OMARCHY_TOOL_COMPOSE="$ef_dir/compose.yml" \
    OMARCHY_TOOL_UDEV_RULES="$ef_dir/webhid.rules" XDG_CONFIG_HOME="$ef_dir/xdg-config" \
    UMU_FOLDERS_PATH="$ef_dir/umu" "$@"
}
ef_status() { ef "$tool" status | jq -c ".modules[\"$1\"] | [.available, .enabled, .applied]"; }
ef_lines() { grep -cxF -- "$1" "$ef_log"; }
ef_default() { ef xdg-mime query default "$1"; }

check "Fedora: both .exe modules are available and off" '[[ $(ef_status exe-icons) == "[true,false,true]" && $(ef_status exe-proton) == "[true,false,true]" ]]'

# Install.
check "Fedora: Proton installs umu-launcher with dnf in one prompt" 'ef "$tool" exe-proton enable && [[ -e $ef_pkgs/umu-launcher && -f $ef_state/exe-proton/umu-installed && $(paste -sd"|" "$ef_log") == "dnf -q repoquery umu-launcher|dnf install -y umu-launcher" && ! -s $ef_dir/curl.log && $(wc -l <"$ef_priv") == 1 && $(ef_status exe-proton) == "[true,true,true]" && $(ef_default application/x-msi) == omarchy-tool-run-exe.desktop ]]'
check "Fedora: the icons install icoutils with dnf in one prompt" 'ef "$tool" exe-icons enable && [[ -e $ef_pkgs/icoutils && -f $ef_state/exe-icons.icoutils-installed && -x $ef_icons_bin && $(ef_lines "dnf install -y icoutils") == 1 && $(wc -l <"$ef_priv") == 2 && $(ef_status exe-icons) == "[true,true,true]" ]]'
check "Fedora: applying again installs nothing and asks for nothing" 'ef OMARCHY_TOOL_PRIV=false "$tool" exe-proton apply && ef OMARCHY_TOOL_PRIV=false "$tool" exe-icons apply && [[ $(wc -l <"$ef_log") == 3 ]]'

# Uninstall: a failed rpm keeps the ownership, so switching off again works.
check "Fedora: a failed rpm -e keeps the ownership of both packages" '! ef EF_RPM=fatal "$tool" exe-proton disable 2>/dev/null && ! ef EF_RPM=fatal "$tool" exe-icons disable 2>/dev/null && [[ -e $ef_pkgs/umu-launcher && -f $ef_state/exe-proton/umu-installed && -e $ef_pkgs/icoutils && -f $ef_state/exe-icons.icoutils-installed ]]'
check "Fedora: so does a failed rpm query" '! ef EF_RPM=query "$tool" exe-proton disable 2>/dev/null && ! ef EF_RPM=query "$tool" exe-icons disable 2>/dev/null && [[ -f $ef_state/exe-proton/umu-installed && -f $ef_state/exe-icons.icoutils-installed ]]'
check "Fedora: Proton removes its own umu-launcher and restores the defaults" 'ef "$tool" exe-proton disable && [[ ! -e $ef_pkgs/umu-launcher && ! -d $ef_state/exe-proton && ! -e $ef_proton_entry && $(tail -n1 "$ef_log") == "rpm -e umu-launcher" && $(ef_default application/x-msi) == old-msi.desktop && -d $ef_dir/umu/umu/compatibilitytools/GE-Proton-existing ]]'
check "Fedora: the icons remove their own icoutils" 'ef "$tool" exe-icons disable && [[ ! -e $ef_pkgs/icoutils && ! -e $ef_icons_bin && ! -e $ef_state/exe-icons.icoutils-installed && $(tail -n1 "$ef_log") == "rpm -e icoutils" ]]'

# Packages that were there before are used and never removed.
touch -- "$ef_pkgs/umu-launcher" "$ef_pkgs/icoutils"
: >"$ef_log"
check "Fedora: earlier packages are neither claimed nor removed" 'ef "$tool" exe-proton enable && ef "$tool" exe-icons enable && [[ ! -e $ef_state/exe-proton/umu-installed && ! -e $ef_state/exe-icons.icoutils-installed ]] && ef "$tool" exe-proton disable && ef "$tool" exe-icons disable && [[ -e $ef_pkgs/umu-launcher && -e $ef_pkgs/icoutils && ! -s $ef_log ]]'
rm -- "$ef_pkgs/umu-launcher" "$ef_pkgs/icoutils"

# Missing when the module looked, but another process installed it first.
: >"$ef_log"
check "Fedora: a package another process installs meanwhile is not claimed" 'ef EF_DNF=race "$tool" exe-proton enable >/dev/null && ef EF_DNF=race "$tool" exe-icons enable >/dev/null && [[ $(ef_status exe-proton) == "[true,true,true]" && $(ef_status exe-icons) == "[true,true,true]" && ! -e $ef_state/exe-proton/umu-installed && ! -e $ef_state/exe-icons.icoutils-installed ]]'
check "Fedora: nor removed" 'ef "$tool" exe-proton disable && ef "$tool" exe-icons disable && [[ -e $ef_pkgs/umu-launcher && -e $ef_pkgs/icoutils ]] && ! grep -q "^rpm -e" "$ef_log"'
rm -- "$ef_pkgs/umu-launcher" "$ef_pkgs/icoutils"
check "Fedora: nor claimed when dnf fails and the package is there" '! ef EF_DNF=locked "$tool" exe-proton enable 2>/dev/null && ! ef EF_DNF=locked "$tool" exe-icons enable 2>/dev/null && [[ -e $ef_pkgs/umu-launcher && -e $ef_pkgs/icoutils && ! -e $ef_state/exe-proton/umu-installed && ! -e $ef_state/exe-icons.icoutils-installed ]]'
ef "$tool" exe-proton enable
ef "$tool" exe-proton disable
ef "$tool" exe-icons disable
rm -- "$ef_pkgs/umu-launcher" "$ef_pkgs/icoutils"

# icoutils removed by hand while the module is on.
ef "$tool" exe-icons enable
rm -- "$ef_pkgs/icoutils"
: >"$ef_log"
check "Fedora: the icons notice that icoutils is gone" '[[ $(ef_status exe-icons) == "[true,true,false]" ]]'
check "Fedora: applying the icons installs icoutils again" 'ef "$tool" exe-icons apply && [[ -e $ef_pkgs/icoutils && -f $ef_state/exe-icons.icoutils-installed && $(<"$ef_log") == "dnf install -y icoutils" && $(ef_status exe-icons) == "[true,true,true]" ]]'
rm -- "$ef_pkgs/icoutils"
check "Fedora: an old claim does not cover a package others reinstalled" 'ef EF_DNF=race "$tool" exe-icons apply >/dev/null && [[ -e $ef_pkgs/icoutils && ! -e $ef_state/exe-icons.icoutils-installed ]] && ef "$tool" exe-icons disable && [[ -e $ef_pkgs/icoutils ]]'
rm -- "$ef_pkgs/icoutils"

# A package another one needs stays, and the module still goes away.
ef "$tool" exe-proton enable
check "Fedora: umu-launcher stays while another package needs it" 'ef EF_RPM=required "$tool" exe-proton disable 2>"$ef_dir/error" && grep -qF "Se conserva umu-launcher" "$ef_dir/error" && [[ -e $ef_pkgs/umu-launcher && ! -d $ef_state/exe-proton ]]'
rm -- "$ef_pkgs/umu-launcher"

# dnf failures.
check "Fedora: a package no repository has is named, in Spanish" '! ef EF_DNF=missing "$tool" exe-icons enable 2>"$ef_dir/error" && [[ $(tail -n1 "$ef_dir/error") == "gfa-tool: Los repositorios habilitados de Fedora Linux 41 (Workstation Edition) no tienen el paquete icoutils. Revisa los repositorios y vuelve a intentarlo." && $(tail -n1 "$ef_log") == "dnf -q repoquery icoutils" ]]'
check "Fedora: and in English" '! ef LC_ALL=C.UTF-8 EF_DNF=missing "$tool" exe-icons enable 2>"$ef_dir/error" && [[ $(tail -n1 "$ef_dir/error") == "gfa-tool: The enabled Fedora Linux 41 (Workstation Edition) repositories do not have the package icoutils. Check your repositories and try again." ]]'
check "Fedora: a failed install claims no package and registers nothing" '! ef EF_DNF=conflict "$tool" exe-proton enable 2>/dev/null && [[ $(ef_status exe-proton) == "[true,false,"* && ! -e $ef_state/exe-proton/umu-installed && ! -e $ef_proton_entry && ! -e $ef_state/exe-icons.icoutils-installed && ! -e $ef_icons_bin && $(ef_default application/x-msi) == old-msi.desktop ]]'
for ef_failure in offline conflict; do
  check "Fedora: dnf failing ($ef_failure) does not blame the repositories" '! ef EF_DNF="$ef_failure" "$tool" exe-proton enable 2>"$ef_dir/error" && grep -qxF "dnf: $ef_failure" "$ef_dir/error" && [[ $(tail -n1 "$ef_dir/error") == "gfa-tool: no se pudo instalar umu-launcher" && ! -e $ef_state/exe-proton/umu-installed ]]'
done

# No repository has umu-launcher: its zipapp, for this user and without
# privileges. ef_bin has no umu-run but what the module adds, and no guard.
ef_umu_run="$HOME/.local/bin/umu-run"
ef_bin="$ef_dir/plain-bin"
mkdir -p "$ef_bin" "${ef_umu_run%/*}"
for ef_command in bash basename chmod cp cut date dirname flock grep jq ln mkdir mktemp readlink realpath rm touch; do
  ln -s -- "$(type -P "$ef_command")" "$ef_bin/$ef_command"
done
printf '#!/bin/bash\nexit 0\n' >"$ef_bin/notify-send"
chmod 700 -- "$ef_bin/notify-send"
printf 'mine\n' >"${ef_umu_run%/*}/other"
ef_zipapp() { ef EF_DNF=missing OMARCHY_TOOL_PRIV=false "$@"; }
ef_zipapp_absent() {
  [[ ! -e $ef_umu_run && ! -L $ef_umu_run && ! -e $ef_state/umu && ! -e $ef_state/exe-proton/umu-zipapp &&
    -z $(compgen -G "$ef_state/.umu.*") && ! -e $ef_proton_entry && $(ef_status exe-proton) == "[true,false,"* ]]
}
: >"$ef_log"
: >"$ef_priv"
check "Fedora: a zipapp with another checksum is refused, in Spanish" '! ef_zipapp EF_UMU=hash "$tool" exe-proton enable 2>"$ef_dir/error" && [[ $(tail -n1 "$ef_dir/error") == "gfa-tool: La descarga de umu-launcher no coincide con su suma SHA-256. No se instaló nada." ]] && ef_zipapp_absent'
check "Fedora: and in English" '! ef_zipapp LC_ALL=C.UTF-8 EF_UMU=hash "$tool" exe-proton enable 2>"$ef_dir/error" && [[ $(tail -n1 "$ef_dir/error") == "gfa-tool: The umu-launcher download does not match its SHA-256 checksum. Nothing was installed." ]] && ef_zipapp_absent'
check "Fedora: a failed zipapp download installs nothing" '! ef_zipapp EF_UMU=offline "$tool" exe-proton enable 2>"$ef_dir/error" && [[ $(tail -n1 "$ef_dir/error") == "gfa-tool: No se pudo descargar umu-launcher. Revisa la conexión y vuelve a intentarlo." ]] && ef_zipapp_absent'
for ef_failure in link empty; do
  check "Fedora: an archive without a plain umu-run ($ef_failure) installs nothing" '! ef_zipapp EF_UMU="$ef_failure" "$tool" exe-proton enable 2>"$ef_dir/error" && [[ $(tail -n1 "$ef_dir/error") == "gfa-tool: no se pudo instalar umu-launcher" ]] && ef_zipapp_absent'
done
: >"$ef_dir/curl.log"
printf '#!/bin/bash\n# someone else\n' >"$ef_umu_run"
check "Fedora: another umu-run in ~/.local/bin is never replaced" '! ef_zipapp "$tool" exe-proton enable 2>"$ef_dir/error" && [[ $(tail -n1 "$ef_dir/error") == "gfa-tool: Ya hay otro umu-run en ~/.local/bin. Muévelo o quítalo y vuelve a intentarlo." && $(tail -n1 "$ef_umu_run") == "# someone else" && ! -s $ef_dir/curl.log ]]'
rm -f -- "$ef_umu_run"
: >"$ef_log"
check "Fedora: without the package, Proton installs the pinned zipapp with no prompt" 'ef_zipapp "$tool" exe-proton enable && [[ -x $ef_umu_run && -x $ef_state/umu/umu-run && $(<"$ef_state/exe-proton/umu-zipapp") == "$ef_umu_run" && ! -e $ef_state/exe-proton/umu-installed && $(<"$ef_log") == "dnf -q repoquery umu-launcher" && ! -s $ef_priv && $(<"$ef_dir/curl.log") == "https://github.com/Open-Wine-Components/umu-launcher/releases/download/1.4.4/umu-launcher-1.4.4-zipapp.tar" && -z $(compgen -G "$ef_state/.umu.*") && $(ef_status exe-proton) == "[true,true,true]" && $("$ef_umu_run" "a b" c) == "zipapp: a b c" ]]'
check "Fedora: applying again downloads nothing" 'ef_zipapp "$tool" exe-proton apply && [[ $(wc -l <"$ef_dir/curl.log") == 1 && $(wc -l <"$ef_log") == 1 ]]'
check "Fedora: opening an .exe finds that umu-run" 'ef PATH="$ef_bin" XDG_CACHE_HOME="$ef_dir/cache" "$ef_state/exe-proton/run-exe" "$ef_dir/game.exe" && grep -qxF "zipapp: $ef_dir/game.exe" "$ef_dir/cache/run-exe.log"'
cp -r -- "$ef_state/exe-proton" "$ef_state/prepare-test"
printf '%s\n' "$ef_dir/no-compat" >"$ef_state/prepare-test/compat-dirs"
check "Fedora: so does preparing GE-Proton" 'ef PATH="$ef_bin" XDG_CACHE_HOME="$ef_dir/cache" bash "$ef_state/prepare-test/prepare.sh" "$ef_dir/prefix" && [[ -f $ef_state/prepare-test/prepared && $(<"$ef_dir/cache/omarchy-tool-proton-prepare.log") == "zipapp: wineboot -u" ]]'
rm -rf -- "$ef_state/prepare-test" "$ef_umu_run"
check "Fedora: applying puts a missing umu-run back" '[[ $(ef_status exe-proton) == "[true,true,false]" ]] && ef_zipapp "$tool" exe-proton apply && [[ -x $ef_umu_run && $(ef_status exe-proton) == "[true,true,true]" ]]'
check "Fedora: Proton removes its zipapp and nothing else" 'ef_zipapp "$tool" exe-proton disable && ef_zipapp_absent && [[ $(<"${ef_umu_run%/*}/other") == mine && ! -d $ef_state/exe-proton && ! -s $ef_priv && $(ef_default application/x-msi) == old-msi.desktop ]] && ! grep -q "^rpm -e" "$ef_log"'
ef_zipapp "$tool" exe-proton enable
printf '#!/bin/bash\n# someone else\n' >"$ef_umu_run"
check "Fedora: an umu-run replaced by the user stays" 'ef_zipapp "$tool" exe-proton disable && [[ $(tail -n1 "$ef_umu_run") == "# someone else" && ! -e $ef_state/umu && ! -d $ef_state/exe-proton ]]'
rm -f -- "$ef_umu_run"

check "Fedora: enabling again after a dnf failure works" 'ef "$tool" exe-proton enable && ef "$tool" exe-icons enable && [[ -f $ef_state/exe-proton/umu-installed && -f $ef_state/exe-icons.icoutils-installed ]]'

# The copied uninstaller takes both packages back in one prompt.
: >"$ef_log"
: >"$ef_priv"
check "Fedora: uninstalling removes both owned packages in one prompt" 'ef bash "$ef_state/uninstall.sh" "$work/missing-plugin" && [[ $(sort "$ef_log") == $'"'"'rpm -e icoutils\nrpm -e umu-launcher'"'"' && $(wc -l <"$ef_priv") == 1 && -z $(ls -A "$ef_pkgs") && ! -e $ef_icons_bin && ! -d $ef_state ]]'
ef_zipapp "$tool" exe-proton enable
check "Fedora: uninstalling removes the zipapp too" '[[ -x $ef_umu_run ]] && ef bash "$ef_state/uninstall.sh" "$work/missing-plugin" && [[ ! -e $ef_umu_run && ! -d $ef_state && -f ${ef_umu_run%/*}/other ]]'
rm -f -- "${ef_umu_run%/*}/other"
