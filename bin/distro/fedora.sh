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

# Fedora ships Docker's engine as moby-engine.
distro_package_name() {
  case $1 in
    docker) printf '%s\n' moby-engine ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# Everything Tool installs is in Fedora's own repositories.
distro_package_ready() {
  return 0
}

distro_package_remove() {
  local package output status=0
  package=$(distro_package_name "$1")
  LC_ALL=C "${distro_owned_query[@]}" "$package" || return 0
  output=$(LC_ALL=C rpm -e "$package" 2>&1) || status=$?
  if ((status == 0)); then
    if [[ -n $output ]]; then printf '%s\n' "$output"; fi
    return 0
  fi
  if grep -qxF 'error: Failed dependencies:' <<<"$output"; then
    printf 'gfa-tool: %s\n' "$(tool_text 'Keeping %1 because another package depends on it.' "$package")" >&2
    return 0
  fi
  if [[ -n $output ]]; then printf '%s\n' "$output" >&2; fi
  return "$status"
}
