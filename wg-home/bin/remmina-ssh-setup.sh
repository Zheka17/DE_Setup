#!/usr/bin/env bash
# Create Remmina SSH profiles for AM5/VM over WireGuard (key auth).
#
# The wg-home RDP profiles use the WireGuard addresses (10.0.0.1 /
# 10.88.0.1). Public-IP SSH profiles do not work from DT (public TCP/22
# times out), while SSH over wg0 with ~/.ssh/id_ed25519 works. This
# script writes matching SSH profiles (protocol=SSH is built into
# Remmina 1.4.44; no remmina-plugin-ssh package is needed):
#
#   sshAM5  ->  zheka@10.0.0.1   ssh_auth=1 (SSH identity file)
#   sshVM   ->  zheka@10.88.0.1  ssh_auth=1 (SSH identity file)
#   ssh_privatekey=$HOME/.ssh/id_ed25519  (no passphrase, see bootstrap)
#
# It also adds ~/.ssh/config aliases am5-wg / vm-wg for the terminal.
# Existing target/legacy (public-IP) SSH profiles are backed up to
# ~/.local/share/remmina-backup-remmina-ssh-<timestamp>/ first.
#
# Usage: bin/remmina-ssh-setup.sh [--only am5|vm] [--dry-run] [--ssh-key PATH]
# Normally run via the wg-home entry point: ./wg-home remmina-ssh [--only ...]

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../servers.env
source "$REPO_DIR/servers.env"

DRY_RUN=0
ONLY="${ONLY:-}"
SSH_KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --only)    ONLY="${2:?--only needs a value}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --ssh-key) SSH_KEY="${2:?--ssh-key needs a value}"; shift 2 ;;
    -h|--help) sed -n '2,23p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
case "$ONLY" in
  ""|am5|vm) ;;
  *) echo "--only must be am5 or vm" >&2; exit 2 ;;
esac
selected_servers() {
  if [[ -n "$ONLY" ]]; then printf '%s' "$ONLY"; else printf 'am5 vm'; fi
}

DATADIR="${XDG_DATA_HOME:-$HOME/.local/share}/remmina"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="${XDG_DATA_HOME:-$HOME/.local/share}/remmina-backup-remmina-ssh-$STAMP"

run() {
  if [[ "$DRY_RUN" == "1" ]]; then echo "DRY-RUN: $*"; else "$@"; fi
}

[[ -f "$SSH_KEY" ]] || {
  echo "SSH key missing: $SSH_KEY (run: ./wg-home bootstrap --client dt)" >&2
  exit 1
}

write_profile() {
  local name="$1" wg_ip="$2" user="$3" file="$4"
  cat > "$file" <<EOF
[remmina]
name=$name
protocol=SSH
server=$wg_ip
username=$user
password=
ssh_auth=1
ssh_privatekey=$SSH_KEY
ssh_passphrase=
ssh_certfile=
ssh_tunnel_enabled=0
ssh_tunnel_auth=0
ssh_tunnel_server=
ssh_tunnel_username=
ssh_tunnel_privatekey=
ssh_tunnel_certfile=
ssh_tunnel_password=
ssh_tunnel_passphrase=
ssh_ciphers=
ssh_kex_algorithms=
ssh_hostkeytypes=
ssh_charset=
ssh_compression=0
ssh_forward_x11=0
ssh_copy_on_select=0
ssh_proxycommand=
ssh_stricthostkeycheck=0
ssh_allow_ssh_rsa=0
ssh_color_scheme=Builtin Dark
sshlogenabled=0
sshlogname=
sshlogfolder=
sshsavesession=0
run_line=
exec=
precommand=
postcommand=
group=
labels=
notes_text=WireGuard via wg0; key auth $SSH_KEY
enable-autostart=0
profile-lock=0
viewmode=4
window_width=1362
window_height=642
window_maximize=0
keyboard_grab=0
audiblebell=0
disablepasswordstoring=0
ignore-tls-errors=1
EOF
  chmod 600 "$file"
}

ensure_wg_alias() {
  local alias="$1" wg_ip="$2" user="$3" port="$4"
  local cfg="$HOME/.ssh/config"
  if grep -qE "^Host[[:space:]]+$alias([[:space:]]|$)" "$cfg" 2>/dev/null; then
    echo "ssh config: Host $alias already present"
    return 0
  fi
  run mkdir -p "$HOME/.ssh"
  [[ "$DRY_RUN" == "1" ]] && { echo "DRY-RUN: append Host $alias to $cfg"; return 0; }
  touch "$cfg"; chmod 600 "$cfg"
  {
    printf '\n# BEGIN wg-home: %s\n' "$alias"
    printf 'Host %s\n' "$alias"
    printf '  HostName %s\n' "$wg_ip"
    printf '  User %s\n' "$user"
    printf '  Port %s\n' "$port"
    printf '  IdentityFile %s\n' "$SSH_KEY"
    printf '  IdentitiesOnly yes\n'
    printf '# END wg-home: %s\n' "$alias"
  } >> "$cfg"
  echo "ssh config: added Host $alias ($wg_ip)"
}

run mkdir -p "$DATADIR"

# Back up and remove legacy public-IP SSH profiles, if any.
shopt -s nullglob
legacy=()
targets=()
for s in $(selected_servers); do
  case "$s" in
    am5)
      legacy+=("$DATADIR"/group_ssh_*138-201-82-251*.remmina)
      targets+=("$DATADIR/group_ssh_sshAM5_${AM5_WG_IP//./-}.remmina")
      ;;
    vm)
      legacy+=("$DATADIR"/group_ssh_*88-198-151-101*.remmina)
      targets+=("$DATADIR/group_ssh_sshVM_${VM_WG_IP//./-}.remmina")
      ;;
  esac
done
existing=()
for f in "${legacy[@]}" "${targets[@]}"; do
  [[ -f "$f" ]] && existing+=("$f")
done
if [[ ${#existing[@]} -gt 0 ]]; then
  run mkdir -p "$BACKUP"
  for f in "${existing[@]}"; do run cp -a "$f" "$BACKUP/"; done
  echo "backup of previous SSH profiles: $BACKUP"
  for f in "${legacy[@]}"; do run rm -f "$f"; done
fi

for s in $(selected_servers); do
  case "$s" in
    am5) name=sshAM5; wg_ip="$AM5_WG_IP"; user="$AM5_SSH_USER"; port="$AM5_SSH_PORT"; alias=am5-wg ;;
    vm)  name=sshVM;  wg_ip="$VM_WG_IP";  user="$VM_SSH_USER";  port="$VM_SSH_PORT";  alias=vm-wg ;;
  esac
  file="$DATADIR/group_ssh_${name}_${wg_ip//./-}.remmina"
  if [[ "$DRY_RUN" == "1" ]]; then
    echo "DRY-RUN: write $file ($name -> $user@$wg_ip)"
  else
    write_profile "$name" "$wg_ip" "$user" "$file"
    echo "wrote $file"
  fi
  ensure_wg_alias "$alias" "$wg_ip" "$user" "$port"
done

cat <<EOF

Done. In Remmina use profile(s): sshAM5 ($AM5_WG_IP), sshVM ($VM_WG_IP)
for the selected server(s): $(selected_servers).
If Remmina was already running, its profile list refreshes automatically;
otherwise restart it. Test from a terminal first:
  ssh am5-wg hostname
  ssh vm-wg  hostname
EOF
