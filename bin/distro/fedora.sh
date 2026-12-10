# shellcheck shell=bash
# Fedora and its derivatives: dnf installs, rpm queries and removes. rpm -e,
# unlike dnf remove, refuses instead of taking dependent packages with it.
# Loaded by distro_load in bin/distro.sh; bin/distro/arch.sh has the same names.
# shellcheck disable=SC2034 # Read by the files that source this one.
distro_query=(rpm -q --quiet --whatprovides)
# Removal checks the exact name: a package that only provides it stays.
distro_owned_query=(rpm -q --quiet)
distro_install=(dnf install -y)
distro_remove=(rpm -e)
# The SSH server (ssh-port module): its package and unit, and the firewall
# it sits behind. Any other running firewall (ufw, nftables) is reported as
# not supported.
distro_ssh_package=openssh-server
distro_ssh_unit=sshd.service
distro_firewalls=(firewalld)
# What 32-bit Windows games need: Vulkan and OpenGL drivers, TLS, X11, sound and
# fonts. Each name carries its architecture, so only distro_owned_query finds
# it: the 64-bit package does not count, and no package provides "name.i686".
distro_proton_libraries=(
  vulkan-loader.i686
  mesa-vulkan-drivers.i686
  mesa-dri-drivers.i686
  mesa-libGL.i686
  gnutls.i686
  libX11.i686
  alsa-lib.i686
  pulseaudio-libs.i686
  freetype.i686
)

# Fedora ships Docker's engine as moby-engine.
distro_package_name() {
  case $1 in
    docker) printf '%s\n' moby-engine ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# Nothing to enable first: Fedora has no multilib. Asking dnf here would make
# the user download the repository metadata, so distro_package_install looks
# for a missing package only after dnf fails.
distro_package_ready() {
  return 0
}

# repoquery succeeds and prints nothing when no enabled repository has the
# package. If repoquery fails (no network), the reason stays unknown.
distro_package_missing() {
  local found
  found=$(dnf -q repoquery "$(distro_package_name "$1")" </dev/null) && [[ -z $found ]]
}

distro_package_install() {
  local name status=0
  local -a names=()
  for name in "$@"; do names+=("$(distro_package_name "$name")"); done
  "${distro_install[@]}" "${names[@]}" || status=$?
  ((status != 0)) || return 0
  for name in "$@"; do
    if distro_package_missing "$name"; then return "$DISTRO_NOT_IN_REPOS"; fi
  done
  return "$status"
}

# fedora_erase <package>...: rpm -e in one transaction. When rpm refuses
# because another package needs one of them, it sets fedora_needed (the
# caller's variable) to true and prints nothing.
fedora_erase() {
  local output status=0
  fedora_needed=false
  output=$(LC_ALL=C rpm -e "$@" 2>&1) || status=$?
  if ((status == 0)); then
    if [[ -n $output ]]; then printf '%s\n' "$output"; fi
    return 0
  fi
  if grep -qxF 'error: Failed dependencies:' <<<"$output"; then
    fedora_needed=true
  elif [[ -n $output ]]; then
    printf '%s\n' "$output" >&2
  fi
  return "$status"
}

# rpm -q exits with 1 when the package is not installed. Any other failure, or
# a 1 that comes with an rpm error (an unreadable database), says nothing about
# the package, so it fails and the caller keeps its ownership for a retry.
#
# Several packages go together, since they may need one another. If rpm refuses,
# each is tried alone, again while any goes away: what is left is needed.
distro_package_remove() {
  local package output status fedora_needed=false progress=true
  local -a installed=() kept=()
  for package in "$@"; do
    package=$(distro_package_name "$package")
    status=0
    output=$(LC_ALL=C "${distro_owned_query[@]}" "$package" 2>&1) || status=$?
    if ((status == 1)) && ! grep -q '^error:' <<<"$output"; then continue; fi
    if ((status != 0)); then
      if [[ -n $output ]]; then printf '%s\n' "$output" >&2; fi
      return "$status"
    fi
    installed+=("$package")
  done
  ((${#installed[@]} > 0)) || return 0
  status=0
  fedora_erase "${installed[@]}" || status=$?
  ((status != 0)) || return 0
  [[ $fedora_needed == true ]] || return "$status"
  if ((${#installed[@]} == 1)); then progress=false; fi
  while [[ $progress == true ]]; do
    progress=false kept=()
    for package in "${installed[@]}"; do
      status=0
      fedora_erase "$package" || status=$?
      if ((status == 0)); then
        progress=true
      elif [[ $fedora_needed == true ]]; then
        kept+=("$package")
      else
        return "$status"
      fi
    done
    installed=("${kept[@]}")
    ((${#installed[@]} > 0)) || return 0
  done
  for package in "${installed[@]}"; do
    printf 'gfa-tool: %s\n' "$(tool_text 'Keeping %1 because another package depends on it.' "$package")" >&2
  done
}
