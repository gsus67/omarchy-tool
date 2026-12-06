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

system_package_remove() {
  distro_package_remove "$1"
}
