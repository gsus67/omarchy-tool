# shellcheck shell=bash
# Called by the protected package helpers for packages installed by Tool.
# Loads this distribution's package commands (bin/distro.sh).

# shellcheck source=bin/distro.sh
source "${BASH_SOURCE[0]%/*}/distro.sh"
distro_load "${BASH_SOURCE[0]%/*}"

# distro_require <prefix>: stops a helper on a distribution without commands.
distro_require() {
  distro_supported && return 0
  printf '%s: %s\n' "$1" "$(tool_text "$DISTRO_UNSUPPORTED")" >&2
  exit 1
}

# system_package_install <name>: installs a package the caller just found
# missing, and reports it (DISTRO_INSTALLED_REPORT) only when this transaction
# installed it. Another process may install it between that check and the
# package manager's lock: pacman and dnf then succeed with "nothing to do", or
# fail, and neither is reported. The output goes through a log for that, in C
# so the message can be recognised. Needs pipefail to return their status.
system_package_install() {
  local log status=0
  log=$(mktemp) || return
  {
    { LC_ALL=C distro_package_install "$1" 2>&3 | tee -a -- "$log" >&4; } 3>&1 | tee -a -- "$log" >&2
  } 4>&1 || status=$?
  if ((status == 0)) && ! grep -qi -- 'nothing to do' "$log" &&
    "${distro_owned_query[@]}" "$(distro_package_name "$1")" >/dev/null 2>&1; then
    printf '%s %s\n' "$DISTRO_INSTALLED_REPORT" "$1"
  fi
  rm -f -- "$log"
  return "$status"
}

system_package_remove() {
  distro_package_remove "$1"
}
