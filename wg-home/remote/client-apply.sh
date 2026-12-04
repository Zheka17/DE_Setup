#!/usr/bin/env bash
# Runs as root on the client via: sudo bash -s -- args < client-apply.sh
set -euo pipefail

CLIENT="${1:?client name}"
CLIENT_MTU="${2:?client mtu}"
CLIENT_WG_AM5="${3:?am5 client ip}"
CLIENT_WG_VM="${4:?vm client ip}"
SERVER_WG_AM5="${5:?am5 server ip}"
SERVER_WG_VM="${6:?vm server ip}"

[[ $EUID -eq 0 ]] || { echo "must run as root" >&2; exit 1; }

WG_DIR=/etc/wireguard
KEY_DIR="$WG_DIR/keys"
PEER_DIR="$WG_DIR/peers"
PRIV="$KEY_DIR/${CLIENT}_private.key"
PUB="$KEY_DIR/${CLIENT}_public.key"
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

render_config() {
  local addrs=()
  [[ -f "$PEER_DIR/am5.conf" ]] && addrs+=("$CLIENT_WG_AM5/32")
  [[ -f "$PEER_DIR/vm.conf"  ]] && addrs+=("$CLIENT_WG_VM/32")
  [[ ${#addrs[@]} -gt 0 ]] || die "no peer files in $PEER_DIR"

  local address_line=""
  local a
  for a in "${addrs[@]}"; do
    address_line+="${address_line:+,}$a"
  done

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
      printf 'Address = %s\n' "$address_line"
      printf 'MTU = %s\n' "$CLIENT_MTU"
      printf 'SaveConfig = false\n'
      printf 'PostUp = wg set %%i private-key %s\n' "$PRIV"
      # With two /32 addresses on wg0, the kernel otherwise uses the first
      # address as source for both peers. Pin the source per server.
      if [[ -f "$PEER_DIR/am5.conf" ]]; then
        printf 'PostUp = ip route replace %s/32 dev %%i src %s\n' \
          "$SERVER_WG_AM5" "$CLIENT_WG_AM5"
      fi
      if [[ -f "$PEER_DIR/vm.conf" ]]; then
        printf 'PostUp = ip route replace %s/32 dev %%i src %s\n' \
          "$SERVER_WG_VM" "$CLIENT_WG_VM"
      fi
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

ensure_utc_rtc() {
  command -v timedatectl >/dev/null 2>&1 || return 0
  if [[ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" != "yes" ]]; then
    log "clock is not NTP-synchronized; leaving the RTC unchanged"
    return 0
  fi
  if [[ "$(timedatectl show -p LocalRTC --value 2>/dev/null)" != "no" ]]; then
    log "switching the RTC to UTC"
    timedatectl set-local-rtc 0 >/dev/null 2>&1 || true
  fi
  if command -v hwclock >/dev/null 2>&1; then
    hwclock --systohc --utc >/dev/null 2>&1 || true
  fi
}

apply_config() {
  ensure_utc_rtc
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
  [[ "$got" == "$(cat "$PUB")" ]] || die "client public key mismatch"
  log "CLIENT_NAME=$CLIENT"
  log "CLIENT_PUBKEY=$got"
  log "CLIENT_WG_ADDR=$(ip -o -4 addr show dev wg0 | awk '{print $4}' | paste -sd, -)"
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

[[ -s "$PRIV" ]] || die "missing private key: $PRIV"
[[ -s "$PUB" ]] || die "missing public key: $PUB"
mkdir -p "$WG_DIR" "$KEY_DIR" "$PEER_DIR"
chmod 700 "$WG_DIR" "$KEY_DIR" "$PEER_DIR"
render_config
validate_config
apply_config
verify
cleanup_old_keys
