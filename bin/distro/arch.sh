# shellcheck shell=bash
# Arch Linux and its derivatives (Omarchy, EndeavourOS, CachyOS): pacman.
# Loaded by distro_load in bin/distro.sh; bin/distro/fedora.sh has the same names.
# shellcheck disable=SC2034 # Read by the files that source this one.
distro_query=(pacman -Q)
# pacman -Q matches the exact name, never what a package provides.
distro_owned_query=(pacman -Q)
distro_install=(pacman -S --needed --noconfirm)
distro_remove=(pacman -R --noconfirm)
# The SSH server (ssh-port module): its package and unit, and the firewalls
# it may sit behind, in the order they are looked for. Any other running
# firewall (firewalld) is reported as not supported.
distro_ssh_package=openssh
distro_ssh_unit=sshd.service
distro_firewalls=(ufw nftables)

distro_package_name() {
  printf '%s\n' "$1"
}

# umu-launcher lives in multilib, which Arch leaves disabled by default.
distro_package_ready() {
  local repositories
  [[ $1 == umu-launcher ]] || return 0
  if ! command -v pacman-conf >/dev/null; then
    printf '%s\n' 'Instala pacman y vuelve a intentarlo.'
    return 1
  fi
  if ! repositories=$(pacman-conf --repo-list); then
    printf '%s\n' 'No se pudo leer la lista de repositorios. Revisa la configuración de pacman.'
    return 1
  fi
  if ! grep -qxF multilib <<<"$repositories"; then
    printf '%s\n' 'El repositorio multilib no está habilitado. Habilítalo antes de activar este módulo.'
    return 1
  fi
}

# Never known for certain here: distro_package_ready covers multilib, and
# pacman names any other missing package itself.
distro_package_missing() {
  return 1
}

distro_package_install() {
  "${distro_install[@]}" "$(distro_package_name "$1")"
}

distro_package_remove() {
  local package=$1 output status
  if output=$(LC_ALL=C "${distro_owned_query[@]}" "$package" 2>&1); then
    if output=$(LC_ALL=C pacman -R --noconfirm "$package" 2>&1); then
      if [[ -n $output ]]; then printf '%s\n' "$output"; fi
      return 0
    else
      status=$?
    fi
    # Only this transaction rejection leaves the package in place as an
    # intentional outcome. Match pacman's C locale and the target name.
    if ((status == 1)) &&
      grep -qxF 'error: failed to prepare transaction (could not satisfy dependencies)' <<<"$output" &&
      grep -qF -- ":: removing $package breaks dependency " <<<"$output"; then
      printf 'gfa-tool: %s\n' "$(tool_text 'Keeping %1 because another package depends on it.' "$package")" >&2
      return 0
    fi
  else
    status=$?
    if ((status == 1)) && [[ $output == "error: package '$package' was not found" ]]; then
      return 0
    fi
  fi
  if [[ -n $output ]]; then printf '%s\n' "$output" >&2; fi
  return "$status"
}
