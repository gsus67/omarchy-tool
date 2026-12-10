# shellcheck shell=bash
# shellcheck disable=SC2154 # work, repo and tool are set by tests/run.sh.
# Sourced by tests/run.sh. Distribution detection reads fake os-release files
# in the scratch tree, never the host's, and Fedora's commands run as fakes.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  printf '%s\n' 'Run this test with bash tests/run.sh.' >&2
  exit 1
fi

distro_dir="$work/distro"
mkdir -p "$distro_dir/bin" "$distro_dir/flat"
printf '%s\n' 'NAME="Fedora Linux"' 'VERSION_ID=41' 'ID=fedora' \
  'PRETTY_NAME="Fedora Linux 41 (Workstation Edition)"' >"$distro_dir/fedora"
printf '%s\n' 'NAME="Ultramarine Linux"' 'ID=ultramarine' 'ID_LIKE=fedora' >"$distro_dir/ultramarine"
printf '%s\n' 'NAME="Rocky Linux"' 'ID=rocky' 'ID_LIKE="rhel centos fedora"' >"$distro_dir/rocky"
touch -- "$distro_dir/ostree-booted"
printf '%s\n' 'NAME=EndeavourOS' 'ID=endeavouros' 'ID_LIKE=arch' >"$distro_dir/endeavouros"
printf '%s\n' 'NAME="Ubuntu"' 'ID=ubuntu' 'ID_LIKE=debian' 'PRETTY_NAME="Ubuntu 24.04 LTS"' >"$distro_dir/ubuntu"
# shellcheck disable=SC2016 # Must stay unexpanded: os-release is data.
printf '%s\n' 'ID=$(touch "$work/distro/sourced")' 'NAME=x' >"$distro_dir/hostile"

# distro_of <os-release>: "<id>|<name>" as bin/distro.sh detects them.
distro_of() {
  OMARCHY_TOOL_OS_RELEASE=$1 "$BASH" -c 'source "$1/bin/distro.sh"; distro_detect; printf "%s|%s\n" "$DISTRO_ID" "$DISTRO_NAME"' _ "$repo"
}
check "distro: Fedora by ID, with its pretty name" '[[ $(distro_of "$distro_dir/fedora") == "fedora|Fedora Linux 41 (Workstation Edition)" ]]'
check "distro: derivatives by ID_LIKE" '[[ $(distro_of "$distro_dir/ultramarine") == "fedora|Ultramarine Linux" && $(distro_of "$distro_dir/endeavouros") == "arch|EndeavourOS" ]]'
check "distro: an ID_LIKE with rhel or centos is not Fedora" '[[ $(distro_of "$distro_dir/rocky") == "unknown|Rocky Linux" ]]'
check "distro: Fedora without dnf is unknown" '[[ $(PATH=/nonexistent distro_of "$distro_dir/fedora") == "unknown|Fedora Linux 41 (Workstation Edition)" ]]'
check "distro: an ostree system is unknown, with its own notice" '[[ $(OMARCHY_TOOL_OSTREE_BOOTED="$distro_dir/ostree-booted" distro_of "$distro_dir/fedora") == "unknown|Fedora Linux 41 (Workstation Edition)" ]] && OMARCHY_TOOL_OSTREE_BOOTED="$distro_dir/ostree-booted" OMARCHY_TOOL_OS_RELEASE="$distro_dir/fedora" "$tool" help >"$distro_dir/help" && grep -qxF "Sistema inmutable (ostree) no compatible. Las funciones que instalan paquetes están desactivadas." "$distro_dir/help"'
check "distro: others are unknown but keep their name" '[[ $(distro_of "$distro_dir/ubuntu") == "unknown|Ubuntu 24.04 LTS" && $(distro_of "$distro_dir/absent") == "unknown|" ]]'
check "distro: os-release is read as data, never run" '[[ $(distro_of "$distro_dir/hostile") == "unknown|x" && ! -e $distro_dir/sourced ]]'

# The helpers' copy is flat: distro.sh, arch.sh and fedora.sh side by side.
cp -- "$repo/bin/distro.sh" "$repo/bin/distro/arch.sh" "$repo/bin/distro/fedora.sh" "$distro_dir/flat/"
distro_commands() {
  OMARCHY_TOOL_OS_RELEASE=$2 bash -c 'source "$1/distro.sh"; distro_load "$1"; printf "%s;%s;%s;%s\n" "${distro_query[*]}" "${distro_install[*]}" "${distro_remove[*]}" "$(distro_package_name docker)"' _ "$1"
}
check "distro: Fedora loads dnf and rpm, nested or flat" '[[ $(distro_commands "$repo/bin" "$distro_dir/fedora") == "rpm -q --quiet --whatprovides;dnf install -y;rpm -e;moby-engine" && $(distro_commands "$distro_dir/flat" "$distro_dir/fedora") == "rpm -q --quiet --whatprovides;dnf install -y;rpm -e;moby-engine" ]]'
check "distro: Arch loads pacman" '[[ $(distro_commands "$distro_dir/flat" "$OMARCHY_TOOL_OS_RELEASE") == "pacman -Q;pacman -S --needed --noconfirm;pacman -R --noconfirm;docker" ]]'
check "distro: unknown commands only fail" '[[ $(distro_commands "$repo/bin" "$distro_dir/ubuntu") == "false;false;false;docker" ]]'

# Fedora removal: rpm -e refuses a package others need, and that is kept.
cat >"$distro_dir/bin/rpm" <<'FAKE'
#!/bin/bash
printf '%s\n' "$*" >>"${TEST_RPM_LOG:?}"
case "$*" in
  '-q --quiet icoutils')
    case ${TEST_RPM_RESULT:-} in
      killed) exit 137 ;;
      database) printf 'error: cannot open Packages database in /usr/lib/sysimage/rpm\n' >&2; exit 1 ;;
    esac
    [[ -f $TEST_RPM_PACKAGE ]] ;;
  '-e icoutils')
    case ${TEST_RPM_RESULT:-} in
      required) printf 'error: Failed dependencies:\n\ticoutils is needed by (installed) example-1.0.x86_64\n' >&2; exit 1 ;;
      fatal) printf 'error: can not open Packages database\n' >&2; exit 1 ;;
    esac
    rm -f -- "$TEST_RPM_PACKAGE"
    ;;
  *) exit 77 ;;
esac
FAKE
chmod +x -- "$distro_dir/bin/rpm"
fedora_remove() {
  PATH="$distro_dir/bin:$PATH" TEST_RPM_LOG="$distro_dir/rpm.log" TEST_RPM_PACKAGE="$distro_dir/icoutils" \
    TEST_RPM_RESULT=${1:-} OMARCHY_TOOL_OS_RELEASE="$distro_dir/fedora" \
    bash -c 'source "$1/bin/localize.sh"; source "$1/bin/system-package.sh"; system_package_remove icoutils' _ "$repo"
}
touch -- "$distro_dir/icoutils"
check "distro: Fedora removes an owned package with rpm -e" 'fedora_remove && [[ ! -e $distro_dir/icoutils && $(tail -n1 "$distro_dir/rpm.log") == "-e icoutils" ]]'
check "distro: Fedora leaves an absent package alone" 'fedora_remove && [[ $(tail -n1 "$distro_dir/rpm.log") == "-q --quiet icoutils" ]]'
touch -- "$distro_dir/icoutils"
check "distro: Fedora keeps a package others need" 'fedora_remove required 2>"$distro_dir/error" && [[ -e $distro_dir/icoutils ]] && grep -qF "otro paquete depende" "$distro_dir/error"'
check "distro: other rpm errors fail" '! fedora_remove fatal 2>"$distro_dir/error" && grep -qF "can not open Packages database" "$distro_dir/error"'
fedora_remove killed 2>/dev/null
fedora_killed=$?
check "distro: a failed rpm query is not an absent package" '[[ $fedora_killed == 137 && -e $distro_dir/icoutils ]]'
check "distro: nor is an rpm error that exits with 1" '! fedora_remove database 2>"$distro_dir/error" && grep -qF "cannot open Packages database" "$distro_dir/error" && [[ $(tail -n1 "$distro_dir/rpm.log") == "-q --quiet icoutils" ]]'

# The CLI and the panel: the name beside the title, unknown hides package work.
check "distro: status names the distribution" '[[ $(OMARCHY_TOOL_OS_RELEASE="$distro_dir/fedora" "$tool" status | jq -r "[.platform.distro, .platform.distroName] | join(\"|\")") == "fedora|Fedora Linux 41 (Workstation Edition)" ]]'
check "distro: help shows it beside the title" '[[ $(OMARCHY_TOOL_OS_RELEASE="$distro_dir/fedora" "$tool" help | head -n1) == "GFA Tool $(jq -r .version "$repo/manifest.json") · Fedora Linux 41 (Workstation Edition)" ]]'
check "distro: unknown turns package modules off" '[[ $(OMARCHY_TOOL_OS_RELEASE="$distro_dir/ubuntu" "$tool" status | jq -c "[.platform.distro, (.modules | .[\"exe-icons\"].available, .[\"exe-proton\"].available, .[\"disk-tiles\"].available, .[\"windows-vm\"].available)]") == "[\"unknown\",false,false,false,false]" ]]'
check "distro: unknown refuses to install, with a notice" '! OMARCHY_TOOL_OS_RELEASE="$distro_dir/ubuntu" "$tool" exe-icons enable 2>"$distro_dir/error" && grep -qF "no está disponible" "$distro_dir/error" && OMARCHY_TOOL_OS_RELEASE="$distro_dir/ubuntu" "$tool" help >"$distro_dir/help" && grep -qxF "Distribución no compatible. Las funciones que instalan paquetes están desactivadas." "$distro_dir/help"'
check "distro: the panel shows the name and the notice" 'grep -qF "\"GFA Tool · \" + root.distroName" "$repo/ToolPanel.qml" && grep -qF "root.distroUnsupported" "$repo/ToolPanel.qml"'
