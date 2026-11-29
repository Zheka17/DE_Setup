#!/usr/bin/env bash
# Runs as root on the client via: sudo bash -s -- args < client-key.sh
set -euo pipefail

CLIENT="${1:?client name}"

[[ $EUID -eq 0 ]] || { echo "must run as root" >&2; exit 1; }

WG_DIR=/etc/wireguard
KEY_DIR="$WG_DIR/keys"
PEER_DIR="$WG_DIR/peers"
PRIV="$KEY_DIR/${CLIENT}_private.key"
PUB="$KEY_DIR/${CLIENT}_public.key"

log() { printf '%s\n' "$*"; }

mkdir -p "$WG_DIR" "$KEY_DIR" "$PEER_DIR"
chmod 700 "$WG_DIR" "$KEY_DIR" "$PEER_DIR"

if [[ ! -s "$PRIV" ]]; then
  ( umask 077; wg genkey > "$PRIV" )
  chmod 600 "$PRIV"
  log "generated $PRIV"
else
  log "keeping existing $PRIV"
fi
wg pubkey < "$PRIV" > "$PUB"
chmod 644 "$PUB"

log "CLIENT_NAME=$CLIENT"
log "CLIENT_PUBKEY=$(cat "$PUB")"
log "STATUS=ok"
