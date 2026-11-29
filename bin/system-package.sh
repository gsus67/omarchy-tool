# shellcheck shell=bash
# Called by the protected package helpers for packages installed by Tool.

system_package_remove() {
  local package=$1 output status
  if output=$(LC_ALL=C pacman -Q "$package" 2>&1); then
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
      printf 'omarchy-tool: %s\n' "$(tool_text 'Keeping %1 because another package depends on it.' "$package")" >&2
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
