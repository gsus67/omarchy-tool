# shellcheck shell=bash
# Which Linux distribution this is, read once from os-release, and its package
# commands. Each supported distribution has a small file in bin/distro/ (flat
# in the protected helpers' folder) that defines the same names:
#
#   distro_query=(...)              exit 0 when the package is installed
#   distro_owned_query=(...)        exit 0 when a package with exactly that
#                                   name is installed (no provides); removal
#                                   checks this before removing it
#   distro_install=(...)            installs without asking
#   distro_remove=(...)             removes the named packages
#   distro_package_name <name>      this distribution's name for a package
#   distro_package_ready <name>     whether the repositories can install it;
#                                   prints the reason (a message key) if not
#   distro_package_remove <name>    removes it, keeping it when another
#                                   package depends on it
#
# Any other distribution keeps those features off: its commands just fail.
# Sourced by bin/gfa-tool and, through bin/system-package.sh, by the helpers.

DISTRO_UNSUPPORTED_GENERIC='Distribución no compatible. Las funciones que instalan paquetes están desactivadas.'
DISTRO_UNSUPPORTED_OSTREE='Sistema inmutable (ostree) no compatible. Las funciones que instalan paquetes están desactivadas.'
# This system's notice (a message key); distro_detect picks it.
DISTRO_UNSUPPORTED=$DISTRO_UNSUPPORTED_GENERIC

# distro_word <word> <list>: whether <word> is one of the words in <list>.
distro_word() {
  local word
  local -a words
  read -ra words <<<"$2"
  for word in "${words[@]}"; do
    [[ $word == "$1" ]] && return 0
  done
  return 1
}

# Sets DISTRO_ID (arch, fedora or unknown), DISTRO_NAME (as os-release names
# it) and DISTRO_UNSUPPORTED. ID first, then ID_LIKE, so Omarchy, EndeavourOS
# or Ultramarine count as their base. An ID_LIKE that also names rhel or
# centos (Rocky, Alma, CentOS Stream) is not Fedora. Image-based systems
# (/run/ostree-booted: Silverblue, Kinoite, Bazzite) are unsupported, and so
# is Fedora without dnf.
#
# OMARCHY_TOOL_OS_RELEASE and OMARCHY_TOOL_OSTREE_BOOTED point detection at
# fake files. The desktop user may always set them; root honours them only
# with OMARCHY_TOOL_TEST=1, which tests/run.sh exports so the suite stays
# isolated whoever runs it. This is no way to escalate privileges: the
# helpers reach root through pkexec, which clears the environment, so none of
# these variables survives into a real privileged run, and whoever can set
# root's environment is root already. Never forward them to a root command.
distro_detect() {
  local file=/etc/os-release ostree=/run/ostree-booted key value id='' like='' pretty='' plain=''
  if ((EUID != 0)) || [[ ${OMARCHY_TOOL_TEST:-} == 1 ]]; then
    if [[ -n ${OMARCHY_TOOL_OS_RELEASE:-} ]]; then file=$OMARCHY_TOOL_OS_RELEASE; fi
    if [[ -n ${OMARCHY_TOOL_OSTREE_BOOTED:-} ]]; then ostree=$OMARCHY_TOOL_OSTREE_BOOTED; fi
  fi
  if [[ $file == /etc/os-release && ! -r $file ]]; then
    file=/usr/lib/os-release
  fi
  if [[ -f $file && -r $file ]]; then
    # Read as data, never sourced.
    while IFS='=' read -r key value || [[ -n $key ]]; do
      value=${value#[\"\']}
      value=${value%[\"\']}
      case $key in
        ID) id=$value ;;
        ID_LIKE) like=$value ;;
        PRETTY_NAME) pretty=$value ;;
        NAME) plain=$value ;;
      esac
    done <"$file"
  fi
  DISTRO_ID=unknown
  DISTRO_UNSUPPORTED=$DISTRO_UNSUPPORTED_GENERIC
  if [[ $id == arch ]] || distro_word arch "$like"; then
    DISTRO_ID=arch
  elif [[ $id == fedora ]] ||
    { distro_word fedora "$like" && ! distro_word rhel "$like" && ! distro_word centos "$like"; }; then
    if command -v dnf >/dev/null 2>&1; then DISTRO_ID=fedora; fi
  fi
  if [[ -e $ostree ]]; then
    DISTRO_ID=unknown
    DISTRO_UNSUPPORTED=$DISTRO_UNSUPPORTED_OSTREE
  fi
  DISTRO_NAME=${pretty:-$plain}
  DISTRO_NAME=${DISTRO_NAME//[^[:print:]]/}
}

distro_supported() {
  [[ $DISTRO_ID != unknown ]]
}

# distro_load <dir>: detects the distribution and loads its commands from
# <dir>/distro/<id>.sh, or <dir>/<id>.sh where the helpers are installed flat.
distro_load() {
  local dir=$1
  distro_detect
  # shellcheck disable=SC2034 # Read by the files that source this one.
  distro_query=(false) distro_owned_query=(false) distro_install=(false) distro_remove=(false)
  distro_package_name() { printf '%s\n' "$1"; }
  distro_package_ready() { printf '%s\n' "$DISTRO_UNSUPPORTED"; return 1; }
  distro_package_remove() { return 0; }
  distro_supported || return 0
  if [[ -f $dir/distro/$DISTRO_ID.sh ]]; then
    # shellcheck source=bin/distro/arch.sh
    source "$dir/distro/$DISTRO_ID.sh"
  else
    # shellcheck source=bin/distro/arch.sh
    source "$dir/$DISTRO_ID.sh"
  fi
}

# distro_package_installed <name>: whether this distribution has it installed.
distro_package_installed() {
  "${distro_query[@]}" "$(distro_package_name "$1")" >/dev/null 2>&1
}
