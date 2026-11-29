# shellcheck shell=bash
# Localization entry point for the desktop user and cached user cleanup.
((EUID != 0)) || return 1
# shellcheck source=bin/localize.sh
source "$(dirname -- "${BASH_SOURCE[0]}")/localize.sh"
