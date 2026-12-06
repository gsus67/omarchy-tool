#!/bin/bash

# Opens or closes the SSH server for the ssh-port module. Run as root through
# pkexec by gfa-tool and, to close, by the uninstaller.
#
#   ssh-port.sh open <port>    start and enable sshd and let <port>/tcp in
#   ssh-port.sh close          take back exactly what open did
#
# The firewall is the first one bin/distro lists that is running: firewalld,
# ufw or nftables; open refuses, before changing anything, when the running
# one is not supported on this distribution. Open adds one rule for one TCP port, and only when the
# firewall does not let that port in already; it never turns the firewall off
# or changes its default policy. What open changed is kept in a root-owned
# state file, so close takes back only that: the rule it added, and sshd only
# if open was the one that started or enabled it.

set -euo pipefail
if ((EUID == 0)); then
  [[ ${BASH_SOURCE[0]} == /usr/local/lib/omarchy-tool/ssh-port.sh ]] || exit 1
  export PATH=/usr/bin:/usr/sbin
  unset CDPATH
fi
helper_dir=${BASH_SOURCE[0]%/*}
# shellcheck source=bin/localize.sh
source "$helper_dir/localize.sh"
# shellcheck source=bin/system-package.sh
source "$helper_dir/system-package.sh"

fail() {
  printf 'ssh-port: %s\n' "$(tool_text "$@")" >&2
  exit 1
}

# Marks the firewall rules this helper adds (ufw and nftables comments).
tag=gfa-tool-ssh
state=/var/lib/omarchy-tool/ssh-port
# Tests run this unprivileged against a scratch state file and fake commands.
if ((EUID != 0)); then
  if [[ -n ${OMARCHY_TOOL_SSH_STATE:-} ]]; then
    state=$OMARCHY_TOOL_SSH_STATE
  elif [[ ${1:-} == close && ! -e $state ]]; then
    exit 0
  else
    fail 'se necesita permiso de administrador'
  fi
fi

valid_port() {
  [[ $1 =~ ^[1-9][0-9]{0,4}$ ]] && (($1 <= 65535))
}

scratch=''
trap '[[ -z $scratch ]] || rm -rf -- "$scratch"' EXIT

if ((EUID == 0)); then
  # shellcheck source=bin/system-trust.sh
  source "$helper_dir/system-trust.sh"
  system_trusted_tree "${state%/*/*}" || fail 'Untrusted system helper path.'
  if [[ -e ${state%/*} || -L ${state%/*} ]]; then
    system_trusted_tree "${state%/*}" || fail 'Untrusted system helper path.'
  fi
  if [[ -e $state || -L $state ]]; then
    if ! [[ -f $state ]] || ! system_trusted "$state"; then fail 'Untrusted system helper path.'; fi
  fi
fi

# The record, read as data: anything malformed is left at its default.
s_port='' s_firewall=none s_allowed=0 s_rule=0 s_started=0 s_enabled=0 s_stamp=''
state_read() {
  local key value
  [[ -f $state ]] || return 0
  while IFS='=' read -r key value; do
    case $key in
      port) valid_port "$value" && s_port=$value ;;
      firewall) [[ $value =~ ^(firewalld|ufw|nftables|none)$ ]] && s_firewall=$value ;;
      allowed) [[ $value =~ ^[01]$ ]] && s_allowed=$value ;;
      rule) [[ $value =~ ^[01]$ ]] && s_rule=$value ;;
      started) [[ $value =~ ^[01]$ ]] && s_started=$value ;;
      enabled) [[ $value =~ ^[01]$ ]] && s_enabled=$value ;;
      stamp) [[ $value =~ ^[0-9a-f-]+$ ]] && s_stamp=$value ;;
    esac
  done <"$state"
  return 0
}

# Written as soon as anything changes, so a close after a half-done open
# still takes back what was done. World-readable: the panel shows it.
state_write() {
  if [[ ! -d ${state%/*} ]]; then
    mkdir -m 0755 -- "${state%/*}"
    if ((EUID == 0)); then system_trusted_tree "${state%/*}" || fail 'Untrusted system helper path.'; fi
  fi
  scratch=$(mktemp -d -- "${state%/*}/.omarchy-tool.XXXXXX")
  printf '%s\n' "port=$s_port" "firewall=$s_firewall" "allowed=$s_allowed" "rule=$s_rule" \
    "started=$s_started" "enabled=$s_enabled" "stamp=$s_stamp" >"$scratch/state"
  chmod 0644 -- "$scratch/state"
  mv -fT -- "$scratch/state" "$state"
  rm -rf -- "$scratch"
  scratch=''
}

# The ports sshd is set to listen on, if it can say (sshd -G needs OpenSSH
# 9.8 or newer; sshd -T also needs the host keys).
sshd_ports() {
  { sshd -G 2>/dev/null || sshd -T 2>/dev/null || :; } | awk '$1 == "port" { print $2 }'
}

# Base chains that filter incoming packets. Their names go to nft as words.
nft_chains() {
  nft -j list chains | jq -r '.nftables[] | .chain? // empty
    | select(.hook == "input" and .type == "filter" and (.family == "inet" or .family == "ip" or .family == "ip6"))
    | [.family, .table, .name] | @tsv'
}

nft_word() {
  [[ $1 =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]] || fail 'Nombre no admitido en las reglas de nftables: %1' "$1"
}

# fw_allows <firewall> <port>: whether that port is let in already, without
# any rule of ours. nftables: only when nothing filters incoming packets.
fw_allows() {
  local port=$2 rules chains
  case $1 in
    firewalld)
      firewall-cmd -q --query-port="$port/tcp" ||
        { [[ $port == 22 ]] && firewall-cmd -q --query-service=ssh; }
      ;;
    ufw)
      rules=$(ufw show added) || fail 'No se pudieron leer las reglas de %1.' ufw
      grep -qE "^ufw (allow|limit)( in)? ($port(/tcp)?$([[ $port == 22 ]] && printf '|OpenSSH'))( comment .*)?$" <<<"$rules"
      ;;
    nftables)
      # A failing nft or jq is an error, never an empty list of chains.
      chains=$(nft_chains) || fail 'No se pudieron leer las reglas de %1.' nftables
      [[ -z $chains ]]
      ;;
    none) return 0 ;;
  esac
}

fw_add() {
  local port=$2 family table chain chains
  case $1 in
    firewalld)
      firewall-cmd -q --permanent --add-port="$port/tcp"
      firewall-cmd -q --add-port="$port/tcp"
      ;;
    ufw)
      ufw allow "$port/tcp" comment "$tag" >/dev/null
      ;;
    nftables)
      chains=$(nft_chains) || fail 'No se pudieron leer las reglas de %1.' nftables
      while IFS=$'\t' read -r family table chain; do
        [[ -n $family ]] || continue
        nft_word "$table"
        nft_word "$chain"
        nft insert rule "$family" "$table" "$chain" tcp dport "$port" accept comment "\"$tag\""
      done <<<"$chains"
      ;;
  esac
}

# fw_remove <firewall> <port>: takes back the rule fw_add added, and nothing
# else: ufw and nftables find it by its comment. Fails, without hiding it,
# when the firewall cannot be read or changed (firewalld stopped, nft or jq
# failing), so the caller keeps the record and close can be tried again.
fw_remove() {
  local port=$2 family table chain handle rules where status
  case $1 in
    firewalld)
      for where in --permanent ''; do
        status=0
        firewall-cmd -q ${where:+"$where"} --query-port="$port/tcp" || status=$?
        case $status in
          0) firewall-cmd -q ${where:+"$where"} --remove-port="$port/tcp" || return 1 ;;
          1) ;;
          *) return 1 ;;
        esac
      done
      ;;
    ufw)
      rules=$(ufw show added) || return 1
      if grep -qxF -- "ufw allow $port/tcp comment '$tag'" <<<"$rules"; then
        ufw delete allow "$port/tcp" >/dev/null || return 1
      fi
      ;;
    nftables)
      rules=$(nft -j list ruleset | jq -r --arg tag "$tag" '.nftables[] | .rule? // empty
        | select(.comment == $tag) | [.family, .table, .chain, (.handle | tostring)] | @tsv') || return 1
      while IFS=$'\t' read -r family table chain handle; do
        [[ $family =~ ^(inet|ip|ip6)$ && $handle =~ ^[0-9]+$ ]] || continue
        nft_word "$table"
        nft_word "$chain"
        nft delete rule "$family" "$table" "$chain" handle "$handle" || return 1
      done <<<"$rules"
      ;;
  esac
}

action=${1:-}
unit=$distro_ssh_unit
state_read
case $action in
  open)
    if (($# != 2)) || ! valid_port "$2"; then fail 'usage: ssh-port.sh open <port 1-65535>'; fi
    port=$2
    distro_require ssh-port
    command -v sshd >/dev/null || fail 'Instala el paquete %1 para usar SSH.' "$distro_ssh_package"
    ports=$(sshd_ports)
    if [[ -n $ports ]] && ! grep -qxF -- "$port" <<<"$ports"; then
      fail 'El servidor SSH no escucha en el puerto %1. Cambia Port en /etc/ssh/sshd_config o elige ese puerto.' "$port"
    fi
    # Checked before anything changes: a firewall Tool cannot add a rule to
    # must not leave sshd started and the port reported open.
    firewall=$(distro_firewall)
    if ! distro_firewall_supported "$firewall"; then
      fail 'Tool no puede abrir el puerto en el cortafuegos %1 en esta distribución. Ábrelo a mano.' "$firewall"
    fi
    # Opened before (maybe another port): take that rule back first, so
    # there is only ever one, and one lost to a reload is added again.
    if [[ $s_rule == 1 ]]; then
      fw_remove "$s_firewall" "$s_port" || fail 'No se pudo quitar la regla del cortafuegos %1. Comprueba que está en marcha y vuelve a intentarlo.' "$s_firewall"
      s_rule=0 s_allowed=0
      state_write
    fi
    s_port=$port
    if ! systemctl is-enabled --quiet -- "$unit"; then
      s_enabled=1
      state_write
      systemctl enable --quiet -- "$unit"
    fi
    if ! systemctl is-active --quiet -- "$unit"; then
      s_started=1
      state_write
      systemctl start -- "$unit"
    fi
    s_firewall=$firewall
    s_stamp=$(distro_firewall_stamp "$s_firewall")
    if ! fw_allows "$s_firewall" "$port"; then
      s_rule=1
      state_write
      fw_add "$s_firewall" "$port"
    fi
    s_allowed=1
    state_write
    ;;
  close)
    (($# == 1)) || fail 'usage: ssh-port.sh close'
    [[ -f $state ]] || exit 0
    # A rule that could not be taken back keeps the record as it is, so the
    # port is not reported closed and close can be tried again.
    if [[ $s_rule == 1 && -n $s_port ]]; then
      fw_remove "$s_firewall" "$s_port" || fail 'No se pudo quitar la regla del cortafuegos %1. Comprueba que está en marcha y vuelve a intentarlo.' "$s_firewall"
    fi
    s_rule=0 s_allowed=0
    state_write
    if [[ $s_started == 1 ]]; then
      systemctl stop -- "$unit"
      s_started=0
      state_write
    fi
    if [[ $s_enabled == 1 ]]; then
      systemctl disable --quiet -- "$unit"
    fi
    rm -f -- "$state"
    # Left only if something else keeps files there (the Windows VM).
    if ((EUID == 0)); then rmdir -- "${state%/*}" 2>/dev/null || :; fi
    ;;
  *) fail 'usage: ssh-port.sh open <port> | close' ;;
esac
