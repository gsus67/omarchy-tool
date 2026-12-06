# shellcheck shell=bash
# shellcheck disable=SC2154 # distro_ssh_unit and distro_ssh_package come from bin/distro.sh, loaded by bin/gfa-tool.
# Module: ssh-port
#
# Opens and closes SSH: starts and enables the SSH server and lets its TCP port
# through the firewall bin/distro picks (firewalld on Fedora; ufw or nftables
# on Arch, whichever is running). bin/ssh-port.sh does that as root through
# pkexec and keeps a world-readable record of what it changed, so close takes
# back only that: the one firewall rule it added, and sshd only if it was the
# one that started or enabled it.
#
# The page shows what the system is doing, not what was asked: sshd running,
# something listening on the port and the firewall letting it in. firewalld
# answers the desktop user; ufw and nftables only answer root, so for them the
# record says whether the rule is there (and, for nftables, whether a reload
# or a reboot has dropped it since).
#
#   gfa-tool ssh-port open [port]   default: the saved port, else 22
#   gfa-tool ssh-port close

SSH_PORT_STATE="${OMARCHY_TOOL_SSH_STATE:-/var/lib/omarchy-tool/ssh-port}"

ssh_port_valid() {
  [[ $1 =~ ^[1-9][0-9]{0,4}$ ]] && (($1 <= 65535))
}

# Packages may put sshd in either folder. Fixed paths, never looked up in PATH.
ssh_port_installed() {
  if [[ -n ${OMARCHY_TOOL_SSHD:-} ]]; then
    [[ -x $OMARCHY_TOOL_SSHD ]]
    return
  fi
  [[ -x /usr/bin/sshd || -x /usr/sbin/sshd ]]
}

ssh_port_available() {
  distro_supported
}

# The record bin/ssh-port.sh keeps, as one JSON object; {} when there is none.
ssh_port_record() {
  local key value row='{}'
  [[ -f $SSH_PORT_STATE && -r $SSH_PORT_STATE ]] || { printf '{}\n'; return 0; }
  while IFS='=' read -r key value; do
    case $key in
      port) ssh_port_valid "$value" || continue ;;
      firewall) [[ $value =~ ^(firewalld|ufw|nftables|none)$ ]] || continue ;;
      allowed | rule | started | enabled) [[ $value =~ ^[01]$ ]] || continue ;;
      stamp) [[ $value =~ ^[0-9a-f-]+$ ]] || continue ;;
      *) continue ;;
    esac
    row=$(jq -c --arg key "$key" --arg value "$value" '.[$key] = $value' <<<"$row")
  done <"$SSH_PORT_STATE"
  printf '%s\n' "$row"
}

# The port to show and open: the one opened, else the saved one, else 22.
ssh_port_port() {
  local port
  port=$(jq -r '.port // empty' <<<"$(ssh_port_record)")
  [[ -n $port ]] || port=$(config_get '.modules["ssh-port"].port // 22 | tostring' -r)
  ssh_port_valid "$port" || port=22
  printf '%s\n' "$port"
}

# ssh_port_firewall_open <firewall> <port> <record>: true, false or null
# (the firewall only answers root and Tool did not open it).
ssh_port_firewall_open() {
  local firewall=$1 port=$2 record=$3 status=0
  case $firewall in
    none) printf 'true\n' ;;
    firewalld)
      firewall-cmd -q --query-port="$port/tcp" </dev/null 2>/dev/null || status=$?
      if ((status == 1)) && [[ $port == 22 ]]; then
        status=0
        firewall-cmd -q --query-service=ssh </dev/null 2>/dev/null || status=$?
      fi
      case $status in
        0) printf 'true\n' ;;
        1) printf 'false\n' ;;
        *) ssh_port_recorded "$firewall" "$port" "$record" ;;
      esac
      ;;
    *) ssh_port_recorded "$firewall" "$port" "$record" ;;
  esac
}

ssh_port_recorded() {
  local firewall=$1 port=$2 record=$3 stamp
  stamp=$(distro_firewall_stamp "$firewall")
  jq -r --arg firewall "$firewall" --arg port "$port" --arg stamp "$stamp" '
    if .port == $port and .firewall == $firewall and .allowed == "1"
      and ($firewall != "nftables" or .rule != "1" or .stamp == $stamp) then true
    elif .port == $port and .firewall == $firewall then false
    else null end' <<<"$record"
}

ssh_port_status() {
  local installed=false active=false listening=false firewall=none supported=true open=null record port
  record=$(ssh_port_record)
  port=$(ssh_port_port)
  if distro_supported && ssh_port_installed; then
    installed=true
    systemctl is-active --quiet -- "$distro_ssh_unit" </dev/null 2>/dev/null && active=true
    if [[ -n $(ss -Hltn "sport = :$port" </dev/null 2>/dev/null) ]]; then listening=true; fi
    firewall=$(distro_firewall)
    # A firewall Tool cannot manage here: whether it lets the port in is
    # unknown, never taken as open.
    if distro_firewall_supported "$firewall"; then
      open=$(ssh_port_firewall_open "$firewall" "$port" "$record")
    else
      supported=false
    fi
  fi
  jq -n --argjson installed "$installed" --arg package "$distro_ssh_package" --argjson port "$port" \
    --argjson active "$active" --argjson listening "$listening" --arg firewall "$firewall" \
    --argjson supported "$supported" --argjson firewallOpen "$open" --argjson record "$record" '
    ($installed and $active and $listening and $firewallOpen == true) as $open
    | {installed: $installed, package: $package, port: $port, sshdActive: $active,
       listening: $listening, firewall: $firewall, firewallSupported: $supported,
       firewallOpen: $firewallOpen, byTool: ($record != {}), open: $open, enabled: $open,
       summary: (if $open then "Abierto" else "Cerrado" end)}'
}

ssh_port_open() {
  local port=${1:-} firewall
  (($# <= 1)) || fail 'usage: gfa-tool ssh-port open [port]'
  [[ -n $port ]] || port=$(ssh_port_port)
  ssh_port_valid "$port" || fail 'usage: gfa-tool ssh-port open [port]'
  ssh_port_installed || fail "$(tool_text 'Instala el paquete %1 para usar SSH.' "$distro_ssh_package")"
  # Refused before any password: the helper could not add a rule to it.
  firewall=$(distro_firewall)
  if ! distro_firewall_supported "$firewall"; then
    fail "$(tool_text 'Tool no puede abrir el puerto en el cortafuegos %1 en esta distribución. Ábrelo a mano.' "$firewall")"
  fi
  system_run ssh-port open "$port" || fail 'No se pudo abrir el puerto SSH.'
  # Saved only once open worked: a refused port is not the one to open next.
  config_update '.modules["ssh-port"].port = ($port | tonumber)' --arg port "$port"
}

ssh_port_close() {
  (($# == 0)) || fail 'usage: gfa-tool ssh-port close'
  # Nothing recorded: Tool did not open it, so there is nothing to take back.
  [[ -e $SSH_PORT_STATE ]] || return 0
  system_run ssh-port close || fail 'No se pudo cerrar el puerto SSH.'
}
