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

privileged_missing_agent() {
  [[ $1 == 127 ]] || return 1
  local no_agent='Error executing command as another user: No authentication agent found.'
  if [[ $3 == true ]]; then
    grep -qxF -- "$no_agent" "$2"
    return
  fi
  local diagnostic
  diagnostic=$(<"$2")
  # Match the pre-exec diagnostics. Exit 127 alone also covers other
  # errors, and dismissing the authentication prompt is exit 126.
  [[ $diagnostic == "$no_agent" ||
     ( $diagnostic != *$'\n'* && $diagnostic == 'Error creating textual authentication agent: '*'/dev/tty'* ) ]]
}

privileged_command() {
  local runner=/usr/bin/pkexec
  local on_omarchy=false
  local hypr_config="${OMARCHY_TOOL_HYPR_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/hypr}/hyprland.lua"
  local privileged_temp privileged_child='' privileged_signal=0 previous_traps rc attempt
  PRIVILEGED_ERROR=''
  if ((EUID != 0)) && [[ -v OMARCHY_TOOL_PRIV ]]; then
    if [[ ${OMARCHY_TOOL_PRIV} == pkexec ]]; then
      runner=pkexec
    else
      ${OMARCHY_TOOL_PRIV:+"$OMARCHY_TOOL_PRIV"} "$@"
      return
    fi
  fi
  # Cached cleanup helpers can source this file without platform.sh.
  if command -v "${OMARCHY_TOOL_OMARCHY:-omarchy}" >/dev/null 2>&1; then
    on_omarchy=true
  fi

  privileged_temp=$(mktemp -d -- "${TMPDIR:-/tmp}/omarchy-tool-pkexec.XXXXXX") || return 1
  previous_traps=$(trap -p HUP INT TERM)
  trap 'privileged_interrupted 129' HUP
  trap 'privileged_interrupted 130' INT
  trap 'privileged_interrupted 143' TERM
  for attempt in first retry; do
    rc=0
    "$runner" "$@" <&0 2>"$privileged_temp/stderr" &
    privileged_child=$!
    if ((privileged_signal != 0)); then
      privileged_interrupted "$privileged_signal"
    fi
    wait "$privileged_child" || rc=$?
    privileged_child=''
    if ((privileged_signal != 0)); then break; fi
    if [[ $attempt != first || $on_omarchy == true || -z ${WAYLAND_DISPLAY:-} ||
          ( -z ${HYPRLAND_INSTANCE_SIGNATURE:-} && ! -f $hypr_config ) ]] ||
       ! privileged_missing_agent "$rc" "$privileged_temp/stderr" "$on_omarchy"; then
      break
    fi
    # Only a missing agent reaches this point, before pkexec reads or runs
    # the command. systemd's start is idempotent. The service is Type=simple
    # so give the agent time to register with polkit before the only retry.
    if timeout 5 systemctl --user start hyprpolkitagent.service </dev/null >/dev/null 2>&1; then
      sleep 0.5 || :
    fi
    if ((privileged_signal != 0)); then break; fi
  done

  if privileged_missing_agent "$rc" "$privileged_temp/stderr" "$on_omarchy"; then
    if [[ $on_omarchy == true ]]; then
      PRIVILEGED_ERROR='Falta un agente de polkit: instala y arranca hyprpolkitagent'
    elif [[ -z ${HYPRLAND_INSTANCE_SIGNATURE:-} && ! -f $hypr_config ]]; then
      PRIVILEGED_ERROR='Falta un agente de polkit. Vuelve a iniciar tu sesión gráfica e inténtalo de nuevo.'
    else
      PRIVILEGED_ERROR='Falta un agente de polkit. Inicia de nuevo tu sesión gráfica o arranca hyprpolkitagent.service con systemctl --user start hyprpolkitagent.service y vuelve a intentarlo.'
    fi
    if ! declare -F fail >/dev/null; then
      # A closed stderr pipe can kill the shell running the printf builtin.
      (printf 'gfa-tool: %s\n' "$(tool_text "$PRIVILEGED_ERROR")" >&2) || :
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
