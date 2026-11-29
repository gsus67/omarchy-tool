# shellcheck shell=bash
# Shared by the backend and helpers that remain after uninstall.

privileged_interrupted() {
  if [[ -z $privileged_child ]]; then
    privileged_signal=$1
    return
  fi

  # TERM can dismiss pkexec before authorization. After exec, pkexec has
  # closed the lock fd and the command can outlive the signal, so reap it
  # before the caller exits. Further signals or a broken stderr must not
  # interrupt this wait.
  trap '' HUP INT TERM PIPE
  kill -TERM "$privileged_child" 2>/dev/null || :
  printf '%s\n' "$(tool_text 'Interrupción solicitada. Esperando a que termine la operación con privilegios.')" >&2 || :
  wait "$privileged_child" 2>/dev/null || :
  cat -- "$privileged_temp/stderr" >&2 || :
  rm -rf -- "$privileged_temp"
  exit "$1"
}

privileged() {
  privileged_command "$@" </dev/null
}

privileged_feed() {
  privileged_command "$@"
}

privileged_command() {
  local runner=/usr/bin/pkexec
  local privileged_temp privileged_child='' privileged_signal=0 previous_traps rc=0
  PRIVILEGED_ERROR=''
  if ((EUID != 0)) && [[ -v OMARCHY_TOOL_PRIV ]]; then
    if [[ ${OMARCHY_TOOL_PRIV} == pkexec ]]; then
      runner=pkexec
    else
      ${OMARCHY_TOOL_PRIV:+"$OMARCHY_TOOL_PRIV"} "$@"
      return
    fi
  fi

  privileged_temp=$(mktemp -d -- "${TMPDIR:-/tmp}/omarchy-tool-pkexec.XXXXXX") || return 1
  previous_traps=$(trap -p HUP INT TERM)
  trap 'privileged_interrupted 129' HUP
  trap 'privileged_interrupted 130' INT
  trap 'privileged_interrupted 143' TERM
  "$runner" "$@" <&0 2>"$privileged_temp/stderr" &
  privileged_child=$!
  if ((privileged_signal != 0)); then
    privileged_interrupted "$privileged_signal"
  fi
  wait "$privileged_child" || rc=$?
  privileged_child=''

  # pkexec emits this diagnostic verbatim and passes the locale to the command.
  if ((rc == 127)) && grep -qxF 'Error executing command as another user: No authentication agent found.' "$privileged_temp/stderr"; then
    PRIVILEGED_ERROR='Falta un agente de polkit: instala y arranca hyprpolkitagent'
    if ! declare -F fail >/dev/null; then
      # A closed stderr pipe can kill the shell running the printf builtin.
      (printf 'omarchy-tool: %s\n' "$(tool_text "$PRIVILEGED_ERROR")" >&2) || :
    fi
  else
    cat -- "$privileged_temp/stderr" >&2 || :
  fi
  rm -rf -- "$privileged_temp"
  trap - HUP INT TERM
  # Bash generated these commands from the caller's own traps.
  eval "$previous_traps"
  if ((privileged_signal != 0)); then
    exit "$privileged_signal"
  fi
  return "$rc"
}
