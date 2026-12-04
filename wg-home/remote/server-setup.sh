#!/usr/bin/env bash
# Runs as root on AM5/VM via:
#   ssh -t host 'sudo bash -s -- args' < server-setup.sh
set -euo pipefail

SERVER="${1:?server name}"
SERVER_WG_ADDR="${2:?server wg address}"
WG_PORT="${3:?wg port}"
SERVER_MTU="${4:?server mtu}"
CLIENT="${5:?client name}"
CLIENT_WG_IP="${6:?client wg ip}"
CLIENT_PUB="${7:?client public key}"

[[ $EUID -eq 0 ]] || { echo "must run as root" >&2; exit 1; }
[[ "$CLIENT_PUB" =~ ^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$ ]] || {
  echo "invalid client public key" >&2; exit 1
}

WG_DIR=/etc/wireguard
KEY_DIR="$WG_DIR/keys"
PEER_DIR="$WG_DIR/peers"
PRIV="$KEY_DIR/${SERVER}_private.key"
PUB="$KEY_DIR/${SERVER}_public.key"
PEER="$PEER_DIR/${CLIENT}.conf"
NEW="$WG_DIR/wg0-new.conf"
MARKER='# Managed by wg-home'

log() { printf '%s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
cleanup() { rm -f "$NEW"; }
trap cleanup EXIT

OLD_KEYS=()
if [[ -f "$WG_DIR/wg0.conf" ]]; then
  while IFS= read -r f; do
    OLD_KEYS+=("$f")
  done < <(grep -oE '/etc/wireguard/[A-Za-z0-9._-]+\.key' "$WG_DIR/wg0.conf" | sort -u)
fi

show_existing() {
  [[ -f "$WG_DIR/wg0.conf" ]] || return 0
  local key
  while IFS= read -r key; do
    log "existing peer in wg0.conf: $key"
  done < <(sed -n 's/^[[:space:]]*PublicKey[[:space:]]*=[[:space:]]*//p' "$WG_DIR/wg0.conf")
  if wg show wg0 >/dev/null 2>&1; then
    while IFS= read -r key; do
      [[ -n "$key" ]] && log "active peer on wg0: $key"
    done < <(wg show wg0 peers)
  fi
}

install_wg() {
  if command -v wg >/dev/null 2>&1 && command -v wg-quick >/dev/null 2>&1; then
    log "wireguard-tools already installed"
    return 0
  fi
  log "installing wireguard-tools"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y --no-install-recommends wireguard-tools
}

ensure_key() {
  mkdir -p "$KEY_DIR"
  chmod 700 "$KEY_DIR"
  if [[ ! -s "$PRIV" ]]; then
    ( umask 077; wg genkey > "$PRIV" )
    chmod 600 "$PRIV"
    log "generated $PRIV"
  else
    log "keeping existing $PRIV"
  fi
  wg pubkey < "$PRIV" > "$PUB"
  chmod 644 "$PUB"
}

write_peer() {
  mkdir -p "$PEER_DIR"
  chmod 700 "$PEER_DIR"
  local tmp
  tmp="$(mktemp "$WG_DIR/.peer.XXXXXX")"
  {
    printf '# client: %s\n' "$CLIENT"
    printf '[Peer]\n'
    printf 'PublicKey = %s\n' "$CLIENT_PUB"
    printf 'AllowedIPs = %s/32\n' "$CLIENT_WG_IP"
  } > "$tmp"
  install -m 600 -o root -g root "$tmp" "$PEER"
  rm -f "$tmp"
  log "wrote $PEER"
}

render_config() {
  local peers=()
  shopt -s nullglob
  peers=("$PEER_DIR"/*.conf)
  shopt -u nullglob
  [[ ${#peers[@]} -gt 0 ]] || die "no peer files in $PEER_DIR"

  (
    umask 077
    {
      printf '%s; edit %s/*.conf, do not hand-edit this file\n' "$MARKER" "$PEER_DIR"
      printf '[Interface]\n'
      printf 'Address = %s\n' "$SERVER_WG_ADDR"
      printf 'ListenPort = %s\n' "$WG_PORT"
      printf 'MTU = %s\n' "$SERVER_MTU"
      printf 'SaveConfig = false\n'
      printf 'PostUp = wg set %%i private-key %s\n' "$PRIV"
      printf '\n'
      local f
      for f in "${peers[@]}"; do
        printf '# --- %s ---\n' "$(basename "$f")"
        cat "$f"
        printf '\n'
      done
    } > "$NEW"
  )
  chown root:root "$NEW"
  chmod 600 "$NEW"
  log "rendered $NEW"
}

validate_config() {
  wg-quick strip "$NEW" >/dev/null || die "wg0.conf failed validation"
  log "wg0.conf parses cleanly"
}

apply_config() {
  systemctl enable wg-quick@wg0 >/dev/null 2>&1 || true
  log "stopping wg0"
  systemctl stop wg-quick@wg0 >/dev/null 2>&1 || true
  if ip link show wg0 >/dev/null 2>&1; then
    wg-quick down wg0 >/dev/null 2>&1 || true
    ip link del dev wg0 >/dev/null 2>&1 || true
  fi
  mv -f "$NEW" "$WG_DIR/wg0.conf"
  log "starting wg0"
  systemctl start wg-quick@wg0
}

verify() {
  sleep 1
  wg show wg0 >/dev/null 2>&1 || die "wg0 did not come up"
  local got
  got="$(wg show wg0 public-key)"
  [[ "$got" == "$(cat "$PUB")" ]] || die "server public key mismatch"
  wg show wg0 peers | grep -qxF "$CLIENT_PUB" || die "client peer missing on server"
  log "SERVER_NAME=$SERVER"
  log "SERVER_PUBKEY=$got"
  log "SERVER_WG_IP=${SERVER_WG_ADDR%%/*}"
  log "STATUS=ok"
}

cleanup_old_keys() {
  local f
  for f in "${OLD_KEYS[@]}"; do
    [[ -f "$f" ]] || continue
    case "$f" in
      "$KEY_DIR"/*) continue ;;
    esac
    log "removing old key file $f"
    rm -f "$f"
  done
}

log "server=$SERVER client=$CLIENT"
show_existing
install_wg
mkdir -p "$WG_DIR"
chmod 700 "$WG_DIR"
ensure_key
write_peer
render_config
validate_config
apply_config
verify
cleanup_old_keys
