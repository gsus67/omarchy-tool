#!/bin/bash
# User-session runner; keep the manual setup's prefix and environment overrides.
set -uo pipefail
helper_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
source "$helper_dir/../i18n.sh"
export WINEPREFIX="${WINEPREFIX:-$HOME/.local/share/umu/default}"
export GAMEID="${GAMEID:-umu-default}"
export PROTONPATH="${PROTONPATH:-GE-Proton}"
# Without a package, the module puts umu-run here. Last, so a package wins.
export PATH="$PATH:$HOME/.local/bin"
[[ -n ${1:-} ]] || exit 1
file=$(realpath -m -- "$1")
cd -- "$(dirname -- "$file")" || exit 1
name=$(basename -- "$file")
case ${file,,} in
  *.msi) cmd=(umu-run msiexec /i "$file") ;;
  *) cmd=(umu-run "$file") ;;
esac

# One private log per launch; run-exe.log points at the latest one.
cache=${XDG_CACHE_HOME:-}
[[ $cache == /* ]] || cache="$HOME/.cache"
log_dir="$cache/run-exe"
latest="$cache/run-exe.log"
log=/dev/null
log_marker='Omarchy Tool Proton log'
# The file name is third-party text: keep a short, inert ASCII slug (byte-wise
# in the C locale so no locale widens the ranges).
safe=$(LC_ALL=C; s=${name//[^A-Za-z0-9._-]/_}; printf '%s' "${s:0:64}")

prune_logs() {
  local LC_ALL=C entry first_line target excess
  local -a logs=()
  target=$(readlink -- "$latest") || target=
  for entry in "$log_dir"/*.log; do
    [[ ! -L $entry && -f $entry && -O $entry ]] || continue
    [[ ${entry##*/} =~ ^[0-9]{8}-[0-9]{6}\.[0-9]{9}-[A-Za-z0-9._-]{1,64}-[0-9]+-[A-Za-z0-9]{8}\.log$ ]] || continue
    IFS= read -r -n "$(("${#log_marker}" + 1))" first_line <"$entry" || continue
    [[ $first_line == "$log_marker" ]] && logs+=("$entry")
  done

  # The C-locale glob sorts by launch timestamp. Skip the current, linked
  # and still-open logs, even if their timestamps are older than the others.
  excess=$((${#logs[@]} - 30))
  for entry in "${logs[@]}"; do
    ((excess > 0)) || break
    [[ $entry != "$log" && run-exe/${entry##*/} != "$target" ]] || continue
    if flock -n -- "$entry" rm -f -- "$entry"; then
      ((excess -= 1))
    fi
  done
}

start_log() {
  local stamp new_log
  flock -x 9 || return
  stamp=$(date +%Y%m%d-%H%M%S.%N) || return
  new_log=$(mktemp -- "$log_dir/$stamp-${safe:-exe}-$$-XXXXXXXX.log") || return
  if ! { exec {log_fd}>>"$new_log" && flock -x "$log_fd" &&
         printf '%s\n' "$log_marker" >&"$log_fd"; }; then
    rm -f -- "$new_log"
    return 1
  fi
  log=$new_log
  # Replace the legacy file or link without following it into its target.
  ln -sfnT -- "run-exe/${log##*/}" "$latest"
  prune_logs
}

notification_body() {
  local value=$1
  # GLib decompresses backslash escapes in notify-send bodies.
  value=${value//\\/\\\\}
  value=${value//&/\&amp;}
  value=${value//</\&lt;}
  printf '%s' "${value//>/\&gt;}"
}

# Only log setup needs the strict umask. The game keeps the caller's.
old_umask=$(umask)
umask 077
if { [[ ! -L $log_dir ]] && mkdir -p -- "$log_dir" &&
     [[ ! -L $log_dir && -O $log_dir ]] && chmod 700 -- "$log_dir"; } 2>/dev/null; then
  start_log 2>/dev/null 9<"$log_dir"
fi
umask "$old_umask"
if [[ $log == /dev/null ]]; then
  if [[ -n ${log_fd:-} ]]; then exec {log_fd}>&-; fi
  exec {log_fd}>/dev/null
fi

{
  printf 'date: %s\n' "$(date '+%Y-%m-%d %H:%M:%S %z')"
  printf 'exe: %q\n' "$file"
  printf 'command:'
  printf ' %q' "${cmd[@]}"
  printf '\n\n'
} >&"$log_fd"

notify-send -i wine -- "$(tool_text 'Ejecutando con Proton')" "$(notification_body "$name")" 2>/dev/null || true
SECONDS=0
"${cmd[@]}" >&"$log_fd" 2>&1 {log_fd}>&-
rc=$?
duration=$SECONDS
printf '\nexit code: %s\nduration: %ss\n' "$rc" "$duration" >&"$log_fd"
exec {log_fd}>&-
if [[ $log != /dev/null && ! -L $log_dir && -O $log_dir ]]; then
  { flock -x 9 && prune_logs; } 2>/dev/null 9<"$log_dir"
fi
if ((rc != 0)); then
  notify-send -u critical -i dialog-error -- "$(tool_text 'Falló: %1' "$name")" \
    "$(notification_body "$(tool_text 'Código %1. Log: %2' "$rc" "$log")")" 2>/dev/null || true
fi
exit "$rc"
