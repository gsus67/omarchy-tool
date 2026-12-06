# shellcheck shell=bash
# shellcheck disable=SC2154 # work, repo, tool and check are set by tests/run.sh.
# Sourced by tests/run.sh. ssh-port: opening and closing SSH against fake
# systemctl, ss, sshd, ufw, nft and firewall-cmd that keep their state in
# files under the scratch tree and log every change. The fakes are only on the
# PATH of the commands below, so the rest of the suite keeps the guards.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  printf '%s\n' 'Run this test with bash tests/run.sh.' >&2
  exit 1
fi

sp_dir="$work/ssh"
sp_bin="$sp_dir/bin"
sp_state="$sp_dir/state"
mkdir -p "$sp_bin" "$sp_state"
sp_fake() {
  { printf '#!/bin/bash\nsp=%q\nprintf "%%s\\n" "${0##*/} $*" >>"$sp/calls"\n' "$sp_state"; cat; } >"$sp_bin/$1"
  chmod 700 -- "$sp_bin/$1"
}
sp_fake systemctl <<'FAKE'
args=("$@")
[[ ${args[1]:-} == --quiet ]] && args=("${args[0]}" "${args[@]:2}")
[[ ${args[1]:-} == -P ]] && args=("${args[0]}" "${args[@]:3}")
unit=${args[-1]}
case ${args[0]} in
  is-active) [[ -e $sp/active.$unit ]] ;;
  is-enabled) [[ -e $sp/enabled.$unit ]] ;;
  start) touch -- "$sp/active.$unit" ;;
  stop) rm -f -- "$sp/active.$unit" ;;
  enable) touch -- "$sp/enabled.$unit" ;;
  disable) rm -f -- "$sp/enabled.$unit" ;;
  show) cat -- "$sp/since" 2>/dev/null || echo 100 ;;
  *) exit 1 ;;
esac
FAKE
sp_fake ss <<'FAKE'
port=${2##*:}
if [[ -e $sp/active.sshd.service && $(cat -- "$sp/sshd-ports" 2>/dev/null || echo 22) == *"$port"* ]]; then
  echo "LISTEN 0 128 0.0.0.0:$port 0.0.0.0:*"
fi
FAKE
sp_fake sshd <<'FAKE'
[[ $1 == -G && -e $sp/sshd-ports ]] || exit 1
sed 's/^/port /' -- "$sp/sshd-ports"
FAKE
sp_fake ufw <<'FAKE'
rules=$sp/ufw-rules
touch -- "$rules"
case "$*" in
  "show added")
    echo "Added user rules (see 'ufw status' for running firewall):"
    if [[ -s $rules ]]; then cat -- "$rules"; else echo '(None)'; fi
    ;;
  "allow "*" comment "*) printf "ufw allow %s comment '%s'\n" "$2" "$4" >>"$rules" ;;
  "delete allow "*) grep -vE "^ufw allow $3( comment .*)?$" -- "$rules" >"$rules.new"; mv -- "$rules.new" "$rules" ;;
  *) exit 1 ;;
esac
FAKE
# Like the real one, firewall-cmd answers nothing while firewalld is stopped.
sp_fake firewall-cmd <<'FAKE'
[[ -e $sp/active.firewalld.service ]] || exit 252
[[ $1 == -q ]] && shift
where=run
[[ $1 == --permanent ]] && { where=perm; shift; }
file=$sp/firewalld-$where
touch -- "$file"
case $1 in
  --query-port=*) grep -qxF -- "${1#*=}" "$file" ;;
  --query-service=*) grep -qxF -- "service ${1#*=}" "$file" ;;
  --add-port=*) echo "${1#*=}" >>"$file" ;;
  --remove-port=*) grep -qxF -- "${1#*=}" "$file" || exit 2; grep -vxF -- "${1#*=}" "$file" >"$file.new"; mv -- "$file.new" "$file" ;;
  *) exit 2 ;;
esac
FAKE
# Rules: "family table chain handle comment", one per line.
sp_fake nft <<'FAKE'
rules=$sp/nft-rules
touch -- "$rules"
# nft-fail: nft itself fails; nft-garbage: it prints what jq cannot read.
[[ -e $sp/nft-fail ]] && exit 1
if [[ -e $sp/nft-garbage && $1 == -j ]]; then echo 'not json'; exit 0; fi
case "$1 $2 $3" in
  "-j list chains") printf '%s\n' '{"nftables":[{"metainfo":{}},{"chain":{"family":"inet","table":"filter","name":"input","hook":"input","type":"filter","prio":0}},{"chain":{"family":"inet","table":"filter","name":"forward","hook":"forward","type":"filter","prio":0}}]}' ;;
  "-j list ruleset") jq -Rn '{nftables: [inputs | split(" ") | {rule: {family: .[0], table: .[1], chain: .[2], handle: (.[3] | tonumber), comment: .[4]}}]}' "$rules" ;;
  "insert rule "*)
    comment=${*: -1}
    [[ $comment == '"'*'"' ]] || exit 1
    comment=${comment//\"/}
    handle=$(($(wc -l <"$rules") + 10))
    echo "$3 $4 $5 $handle $comment" >>"$rules"
    ;;
  "delete rule "*) grep -vxE "$3 $4 $5 $7 .*" -- "$rules" >"$rules.new"; mv -- "$rules.new" "$rules" ;;
  *) exit 1 ;;
esac
FAKE

sp_os_fedora="$sp_dir/os-fedora"
printf '%s\n' 'NAME="Fedora Linux"' 'ID=fedora' >"$sp_os_fedora"
sp_config="$OMARCHY_TOOL_CONFIG_DIR/config.json"
# Each block starts from the default port: no record and no saved port.
sp_reset() {
  rm -rf -- "$sp_state" "$OMARCHY_TOOL_SSH_STATE"
  if [[ -f $sp_config ]]; then
    jq 'del(.modules["ssh-port"])' "$sp_config" >"$sp_config.new" && mv -- "$sp_config.new" "$sp_config"
  fi
  mkdir -p -- "$sp_state"
  printf 'ENABLED=yes\n' >"$OMARCHY_TOOL_UFW_CONF"
  touch -- "$sp_state/active.ufw.service"
}
sp() { PATH="$sp_bin:$PATH" OMARCHY_TOOL_SSHD="$sp_bin/sshd" "$tool" "$@"; }
spq() { sp status | jq -r ".modules[\"ssh-port\"]$1"; }
sp_changes() { grep -vE '^(systemctl (is-active|is-enabled|show)|ss |sshd |ufw show|nft -j list|firewall-cmd -q (--permanent )?--query)' "$sp_state/calls" 2>/dev/null || :; }
sp_reset

check "ssh-port: no sshd, no system commands and Not installed" '[[ $("$tool" status | jq -r ".modules[\"ssh-port\"] | [.installed, .summary] | @tsv") == "false	Sin instalar" && ! -e $sp_state/calls ]]'
check "ssh-port: real state is read: closed, firewall unknown without a record" '[[ $(spq "| [.sshdActive, .listening, .firewall, .firewallOpen, .open, .byTool, .summary] | map(tostring) | @tsv") == "false	false	ufw	null	false	false	Cerrado" ]]'
: >"$OMARCHY_TOOL_TEST_PRIV_LOG"
check "ssh-port: bad ports are refused before any password" '! sp ssh-port open 0 2>/dev/null && ! sp ssh-port open 65536 2>/dev/null && ! sp ssh-port open "22;x" 2>/dev/null && ! sp ssh-port open " 22" 2>/dev/null && ! sp ssh-port open 22 23 2>/dev/null && [[ ! -s $OMARCHY_TOOL_TEST_PRIV_LOG ]]'
check "ssh-port: the helper refuses bad ports too" '! PATH="$sp_bin:$PATH" bash "$repo/bin/ssh-port.sh" open 022 2>/dev/null && ! PATH="$sp_bin:$PATH" bash "$repo/bin/ssh-port.sh" open "1 2" 2>/dev/null && [[ -z $(sp_changes) && ! -e $OMARCHY_TOOL_SSH_STATE ]]'
printf '22\n' >"$sp_state/sshd-ports"
check "ssh-port: a port sshd does not listen on is refused" '! sp ssh-port open 2222 2>"$sp_dir/err" && grep -qF "no escucha en el puerto 2222" "$sp_dir/err" && [[ -z $(sp_changes) && ! -e $OMARCHY_TOOL_SSH_STATE ]]'
check "ssh-port: a refused port is not saved" '[[ -z $(jq -r ".modules[\"ssh-port\"].port // empty" "$sp_config" 2>/dev/null) ]]'

sp_reset
printf '22\n' >"$sp_state/sshd-ports"
sp ssh-port open
check "ssh-port: ufw: open starts sshd and adds one tagged rule" '[[ $(cat "$sp_state/ufw-rules") == "ufw allow 22/tcp comment '"'gfa-tool-ssh'"'" && -e $sp_state/active.sshd.service && -e $sp_state/enabled.sshd.service ]]'
check "ssh-port: ufw: status is open, by Tool" '[[ $(spq "| [.sshdActive, .listening, .firewallOpen, .open, .byTool, .port] | @tsv") == "true	true	true	true	true	22" && $(spq .summary) == "Abierto en el puerto 22" ]]'
check "ssh-port: the record is world-readable" '[[ $(stat -c %a "$OMARCHY_TOOL_SSH_STATE") == 644 ]] && grep -qxF rule=1 "$OMARCHY_TOOL_SSH_STATE"'
printf 'ufw allow 80/tcp\n' >>"$sp_state/ufw-rules"
sp ssh-port close
check "ssh-port: ufw: close takes back only its rule and sshd" '[[ $(cat "$sp_state/ufw-rules") == "ufw allow 80/tcp" && ! -e $sp_state/active.sshd.service && ! -e $sp_state/enabled.sshd.service && ! -e $OMARCHY_TOOL_SSH_STATE ]]'
check "ssh-port: closing again asks for nothing" ': >"$OMARCHY_TOOL_TEST_PRIV_LOG"; sp ssh-port close && [[ ! -s $OMARCHY_TOOL_TEST_PRIV_LOG ]]'

sp_reset
printf '22\n' >"$sp_state/sshd-ports"
touch -- "$sp_state/active.sshd.service" "$sp_state/enabled.sshd.service"
printf 'ufw allow 22/tcp\n' >"$sp_state/ufw-rules"
sp ssh-port open
check "ssh-port: what was open already gets no new rule" '[[ $(cat "$sp_state/ufw-rules") == "ufw allow 22/tcp" && -z $(sp_changes) ]] && grep -qxF rule=0 "$OMARCHY_TOOL_SSH_STATE"'
sp ssh-port close
check "ssh-port: close keeps what Tool did not open" '[[ $(cat "$sp_state/ufw-rules") == "ufw allow 22/tcp" && -e $sp_state/active.sshd.service && -e $sp_state/enabled.sshd.service && -z $(sp_changes) ]]'
check "ssh-port: running outside Tool reads as SSH active" '[[ $(spq "| [.sshdActive, .byTool] | @tsv") == "true	false" && $(spq .summary) == "SSH activo, puerto cerrado" ]]'

sp_reset
printf 'ENABLED=no\n' >"$OMARCHY_TOOL_UFW_CONF"
touch -- "$sp_state/active.nftables.service"
printf 'inet filter input 3 mine\n' >"$sp_state/nft-rules"
printf '2222\n' >"$sp_state/sshd-ports"
sp ssh-port open 2222
check "ssh-port: nftables (ufw disabled): one tagged rule in the input chain" '[[ $(cat "$sp_state/nft-rules") == $'"'"'inet filter input 3 mine\ninet filter input 11 gfa-tool-ssh'"'"' && $(spq .firewall) == nftables && $(spq .open) == true && $(spq .port) == 2222 ]]'
check "ssh-port: the chosen port is saved" '[[ $(jq -r ".modules[\"ssh-port\"].port" "$OMARCHY_TOOL_CONFIG_DIR/config.json") == 2222 ]]'
printf '200\n' >"$sp_state/since"
check "ssh-port: nftables: a reload shows the port closed again" '[[ $(spq "| [.firewallOpen, .open] | @tsv") == "false	false" ]]'
sp ssh-port close
check "ssh-port: nftables: close deletes only its rule" '[[ $(cat "$sp_state/nft-rules") == "inet filter input 3 mine" && ! -e $OMARCHY_TOOL_SSH_STATE ]]'

sp_reset
rm -f -- "$sp_state/active.ufw.service"
touch -- "$sp_state/active.firewalld.service"
printf 'service ssh\n' >"$sp_state/firewalld-run"
check "ssh-port: firewalld: the ssh service counts as open for 22" '[[ $(OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" spq "| [.firewall, .firewallOpen, .package] | @tsv") == "firewalld	true	openssh-server" ]]'
rm -f -- "$sp_state/firewalld-run"
OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" sp ssh-port open 22
check "ssh-port: firewalld: open adds the port, runtime and permanent" '[[ $(cat "$sp_state/firewalld-run") == 22/tcp && $(cat "$sp_state/firewalld-perm") == 22/tcp && $(OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" spq .open) == true ]]'
OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" sp ssh-port close
check "ssh-port: firewalld: close removes it" '[[ ! -s $sp_state/firewalld-run && ! -s $sp_state/firewalld-perm && $(OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" spq .firewallOpen) == false ]]'

sp_reset
rm -f -- "$sp_state/active.ufw.service"
sp ssh-port open
check "ssh-port: no firewall: open only starts sshd" '[[ $(spq "| [.firewall, .firewallOpen, .open] | @tsv") == "none	true	true" ]] && ! grep -qE "^(ufw|nft|firewall-cmd) " "$sp_state/calls"'
printf 'port=22\nfirewall=x;rm\nrule=yes\nstarted=1\n' >"$OMARCHY_TOOL_SSH_STATE"
sp ssh-port close
check "ssh-port: a malformed record is read as data" '[[ ! -e $sp_state/active.sshd.service && ! -e $OMARCHY_TOOL_SSH_STATE ]] && ! grep -qE "^(ufw|nft|firewall-cmd) " "$sp_state/calls"'

sp_reset
rm -f -- "$sp_state/active.ufw.service"
sp ssh-port open
check "ssh-port: no firewall: the status says so" '[[ $(spq .summary) == "Abierto en el puerto 22, sin cortafuegos" ]]'

# A firewall the distribution does not support is never read as no firewall.
sp_reset
rm -f -- "$sp_state/active.ufw.service"
touch -- "$sp_state/active.firewalld.service"
check "ssh-port: Arch + firewalld: not supported, never open" '[[ $(spq "| [.firewall, .firewallSupported, .firewallOpen, .open] | map(tostring) | @tsv") == "firewalld	false	null	false" && $(spq .summary) == "Cortafuegos firewalld no compatible" ]]'
: >"$OMARCHY_TOOL_TEST_PRIV_LOG"
check "ssh-port: Arch + firewalld: open fails before any password" '! sp ssh-port open 2>"$sp_dir/err" && grep -qF "cortafuegos firewalld en esta distribución" "$sp_dir/err" && [[ ! -s $OMARCHY_TOOL_TEST_PRIV_LOG && -z $(sp_changes) && ! -e $OMARCHY_TOOL_SSH_STATE ]]'
check "ssh-port: Arch + firewalld: the helper refuses too, before starting sshd" '! PATH="$sp_bin:$PATH" bash "$repo/bin/ssh-port.sh" open 22 2>/dev/null && [[ -z $(sp_changes) && ! -e $OMARCHY_TOOL_SSH_STATE && ! -e $sp_state/active.sshd.service ]]'
sp_reset
check "ssh-port: Fedora + ufw: not supported, never open" '[[ $(OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" spq "| [.firewall, .firewallSupported, .open] | map(tostring) | @tsv") == "ufw	false	false" ]]'
: >"$OMARCHY_TOOL_TEST_PRIV_LOG"
check "ssh-port: Fedora + ufw: open fails before any password" '! OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" sp ssh-port open 2>"$sp_dir/err" && grep -qF "cortafuegos ufw" "$sp_dir/err" && [[ ! -s $OMARCHY_TOOL_TEST_PRIV_LOG && -z $(sp_changes) && ! -e $OMARCHY_TOOL_SSH_STATE ]]'
sp_reset
rm -f -- "$sp_state/active.ufw.service"
touch -- "$sp_state/active.nftables.service"
check "ssh-port: Fedora + nftables: not supported" '[[ $(OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" spq "| [.firewall, .firewallSupported] | map(tostring) | @tsv") == "nftables	false" ]]'

# nft or jq failing is an error, never "nothing filters incoming packets".
for sp_break in nft-fail nft-garbage; do
  sp_reset
  printf 'ENABLED=no\n' >"$OMARCHY_TOOL_UFW_CONF"
  touch -- "$sp_state/active.nftables.service" "$sp_state/$sp_break"
  check "ssh-port: nftables ($sp_break): open fails and adds nothing" '! sp ssh-port open 2>"$sp_dir/err" && grep -qF "reglas de nftables" "$sp_dir/err" && [[ ! -s $sp_state/nft-rules && $(spq .open) == false ]] && ! grep -qxF allowed=1 "$OMARCHY_TOOL_SSH_STATE" && ! grep -qF "nft insert" "$sp_state/calls"'
done
sp_reset
printf 'ENABLED=no\n' >"$OMARCHY_TOOL_UFW_CONF"
touch -- "$sp_state/active.nftables.service"
sp ssh-port open
touch -- "$sp_state/nft-garbage"
check "ssh-port: nftables: a failing close keeps the record and the rule" '! sp ssh-port close 2>/dev/null && grep -qxF rule=1 "$OMARCHY_TOOL_SSH_STATE" && [[ $(cut -d" " -f5 "$sp_state/nft-rules") == gfa-tool-ssh && -e $sp_state/active.sshd.service ]]'
rm -f -- "$sp_state/nft-garbage"
sp ssh-port close
check "ssh-port: nftables: close works once nft answers again" '[[ ! -s $sp_state/nft-rules && ! -e $OMARCHY_TOOL_SSH_STATE ]]'

# Closing with firewalld stopped cannot take the rule back: the record stays.
sp_reset
rm -f -- "$sp_state/active.ufw.service"
touch -- "$sp_state/active.firewalld.service"
OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" sp ssh-port open 22
rm -f -- "$sp_state/active.firewalld.service"
check "ssh-port: firewalld stopped: close fails and keeps the record" '! OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" sp ssh-port close 2>"$sp_dir/err" && grep -qF "cortafuegos firewalld" "$sp_dir/err" && grep -qxF rule=1 "$OMARCHY_TOOL_SSH_STATE" && grep -qxF allowed=1 "$OMARCHY_TOOL_SSH_STATE" && [[ $(cat "$sp_state/firewalld-perm") == 22/tcp && -e $sp_state/active.sshd.service ]]'
touch -- "$sp_state/active.firewalld.service"
OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" sp ssh-port close
check "ssh-port: firewalld running again: close takes it back" '[[ ! -s $sp_state/firewalld-perm && ! -s $sp_state/firewalld-run && ! -e $OMARCHY_TOOL_SSH_STATE && ! -e $sp_state/active.sshd.service ]]'

sp_reset
printf '22\n' >"$sp_state/sshd-ports"
sp ssh-port open
# The repo's uninstaller: the copy in the state folder went with an earlier
# uninstall test.
PATH="$sp_bin:$PATH" OMARCHY_TOOL_SSHD="$sp_bin/sshd" bash "$repo/bin/uninstall.sh" "$work/missing-plugin" >/dev/null
check "ssh-port: uninstall closes what Tool opened" '[[ ! -s $sp_state/ufw-rules && ! -e $sp_state/active.sshd.service && ! -e $OMARCHY_TOOL_SSH_STATE ]]'

# A close that fails (firewalld stopped) warns and the uninstall goes on.
sp_reset
rm -f -- "$sp_state/active.ufw.service"
touch -- "$sp_state/active.firewalld.service"
OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" sp ssh-port open 22
rm -f -- "$sp_state/active.firewalld.service"
OMARCHY_TOOL_OS_RELEASE="$sp_os_fedora" PATH="$sp_bin:$PATH" OMARCHY_TOOL_SSHD="$sp_bin/sshd" bash "$repo/bin/uninstall.sh" "$work/missing-plugin" >/dev/null 2>"$sp_dir/err" || :
check "ssh-port: uninstall warns when close fails and keeps the record" 'grep -qF "No se pudo cerrar el puerto SSH. Quita a mano" "$sp_dir/err" && grep -qxF rule=1 "$OMARCHY_TOOL_SSH_STATE"'
rm -f -- "$OMARCHY_TOOL_SSH_STATE"
rm -rf "$OMARCHY_TOOL_CONFIG_DIR" "$OMARCHY_TOOL_STATE_DIR" "$sp_dir"
