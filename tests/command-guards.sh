# shellcheck shell=bash
# Sourced by tests that launch the backend. Fixture bins can precede these
# guards, but every PATH used to run the backend must retain the guards.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  printf '%s\n' 'Run this test with bash tests/run.sh.' >&2
  exit 1
fi

test_guard_init() {
  local command
  if ((EUID == 0)); then
    printf 'FAIL - run backend tests as an unprivileged user\n' >&2
    return 1
  fi
  test_guard_dir=$1/command-guards
  export OMARCHY_TOOL_TEST_GUARD_LOG="$1/blocked-commands"
  mkdir -- "$test_guard_dir" || return
  cat >"$test_guard_dir/reject" <<'GUARD' || return
#!/bin/bash
printf '%s\n' "${0##*/}" >>"${OMARCHY_TOOL_TEST_GUARD_LOG:?}"
printf 'Missing test fixture for %s\n' "${0##*/}" >&2
exit 125
GUARD
  chmod 700 -- "$test_guard_dir/reject" || return
  for command in pkexec sudo doas docker docker-compose pacman pacman-conf paccache rpm dnf \
      journalctl systemctl systemd-run nft iptables ip6tables ufw firewall-cmd sshd udevadm mount umount nsenter setfacl socat \
      omarchy-windows-vm omarchy-launch-webapp omarchy-plugin-update omarchy-dns \
      hyprctl xdg-mime umu-run; do
    ln -s -- reject "$test_guard_dir/$command" || return
  done
  export PATH="$test_guard_dir:$PATH"
}

test_guard_verify() {
  if [[ -s $OMARCHY_TOOL_TEST_GUARD_LOG ]]; then
    printf 'Missing test fixtures:\n' >&2
    cat -- "$OMARCHY_TOOL_TEST_GUARD_LOG" >&2
    return 1
  fi
}

test_guard_cleanup() {
  local rc=$1
  if ! test_guard_verify; then
    printf 'FAIL - unexpected system command\n' >&2
    rc=1
  fi
  rm -rf -- "$2"
  exit "$rc"
}
