#!/usr/bin/env bash
# Shared helpers for wg-home. Sourced by ./wg-home and remote scripts.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVERS_ENV="$REPO_DIR/servers.env"
CLIENTS_DIR="$REPO_DIR/clients"
LOG_DIR="$REPO_DIR/logs"
WORK_TMP="${WG_HOME_TMP:-${XDG_CACHE_HOME:-$HOME/.cache}/wg-home/tmp}"
SSH_KEY="${SSH_KEY:-$HOME/.ssh/id_ed25519}"
CLIENT="${CLIENT:-}"
ONLY="${ONLY:-}"
DRY_RUN="${DRY_RUN:-0}"
YES="${YES:-0}"
TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
LOG_FILE=""

if [[ -t 1 ]]; then
  C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YEL=$'\033[33m'
  C_BLU=$'\033[34m'; C_BOLD=$'\033[1m'; C_OFF=$'\033[0m'
else
  C_RED=""; C_GRN=""; C_YEL=""; C_BLU=""; C_BOLD=""; C_OFF=""
fi

init_log() {
  mkdir -p "$LOG_DIR" "$WORK_TMP"
  LOG_FILE="$LOG_DIR/${TIMESTAMP}-${CLIENT:-local}.log"
  : > "$LOG_FILE"
  chmod 600 "$LOG_FILE"
}

log() {
  local msg="$*"
  printf '%s\n' "$msg"
  if [[ -n "$LOG_FILE" ]]; then
    printf '%s\n' "$msg" >> "$LOG_FILE"
  fi
  return 0
}

info()  { log "${C_BLU}==>${C_OFF} $*"; }
ok()    { log "${C_GRN}OK${C_OFF}  $*"; }
warn()  { log "${C_YEL}WARN${C_OFF} $*" >&2; }
die()   { log "${C_RED}ERR${C_OFF} $*" >&2; exit 1; }

stage() {
  log ""
  log "${C_BOLD}============================================================${C_OFF}"
  log "${C_BOLD}$*${C_OFF}"
  log "${C_BOLD}============================================================${C_OFF}"
}

confirm() {
  local prompt="${1:-Continue?}"
  [[ "$YES" == "1" || "$DRY_RUN" == "1" ]] && return 0
  local reply
  read -r -p "$prompt [y/N] " reply
  [[ "$reply" =~ ^[Yy]$ ]] || die "aborted by user"
}

run() {
  if [[ "$DRY_RUN" == "1" ]]; then
    log "DRY-RUN: $*"
    return 0
  fi
  "$@"
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing command: $1"
}

load_servers() {
  [[ -f "$SERVERS_ENV" ]] || die "missing $SERVERS_ENV"
  # shellcheck disable=SC1090
  source "$SERVERS_ENV"
  : "${WG_PORT:?WG_PORT missing}"
  : "${SERVER_MTU:?SERVER_MTU missing}"
}

load_client() {
  [[ -n "$CLIENT" ]] || die "use --client dt|nb (or set CLIENT)"
  local f="$CLIENTS_DIR/$CLIENT.env"
  [[ -f "$f" ]] || die "missing client env: $f"
  # shellcheck disable=SC1090
  source "$f"
  : "${CLIENT_NAME:?}"
  : "${CLIENT_WG_AM5:?}"
  : "${CLIENT_WG_VM:?}"
  : "${CLIENT_MTU:?}"
  : "${CLIENT_KEEPALIVE:?}"
  [[ "$CLIENT_NAME" == "$CLIENT" ]] || die "client env mismatch: $f"
}

server_host() {
  case "$1" in
    am5) printf '%s' "$AM5_HOST" ;;
    vm)  printf '%s' "$VM_HOST" ;;
    *) die "unknown server: $1" ;;
  esac
}

server_wg_ip() {
  case "$1" in
    am5) printf '%s' "$AM5_WG_IP" ;;
    vm)  printf '%s' "$VM_WG_IP" ;;
    *) die "unknown server: $1" ;;
  esac
}

server_wg_addr() {
  case "$1" in
    am5) printf '%s' "$AM5_WG_ADDR" ;;
    vm)  printf '%s' "$VM_WG_ADDR" ;;
    *) die "unknown server: $1" ;;
  esac
}

server_ssh_user() {
  case "$1" in
    am5) printf '%s' "$AM5_SSH_USER" ;;
    vm)  printf '%s' "$VM_SSH_USER" ;;
    *) die "unknown server: $1" ;;
  esac
}

server_ssh_port() {
  case "$1" in
    am5) printf '%s' "$AM5_SSH_PORT" ;;
    vm)  printf '%s' "$VM_SSH_PORT" ;;
    *) die "unknown server: $1" ;;
  esac
}

server_label() {
  case "$1" in
    am5) printf 'AM5' ;;
    vm)  printf 'VM' ;;
    *) die "unknown server: $1" ;;
  esac
}

client_wg_ip() {
  case "$1" in
    am5) printf '%s' "$CLIENT_WG_AM5" ;;
    vm)  printf '%s' "$CLIENT_WG_VM" ;;
    *) die "unknown server: $1" ;;
  esac
}

selected_servers() {
  if [[ -n "$ONLY" ]]; then
    case "$ONLY" in
      am5|vm) printf '%s' "$ONLY" ;;
      *) die "--only must be am5 or vm" ;;
    esac
  else
    printf 'am5 vm'
  fi
}

ssh_base() {
  local server="$1"; shift
  ssh -i "$SSH_KEY" -o IdentitiesOnly=yes -o ConnectTimeout=10 \
    -o StrictHostKeyChecking=accept-new \
    -p "$(server_ssh_port "$server")" \
    "$(server_ssh_user "$server")@$(server_host "$server")" "$@"
}

ssh_batch() {
  local server="$1"; shift
  ssh -i "$SSH_KEY" -o IdentitiesOnly=yes -o BatchMode=yes \
    -o StrictHostKeyChecking=accept-new \
    -o ConnectTimeout=5 -p "$(server_ssh_port "$server")" \
    "$(server_ssh_user "$server")@$(server_host "$server")" "$@"
}

ssh_tty() {
  local server="$1"; shift
  ssh -t -i "$SSH_KEY" -o IdentitiesOnly=yes -o ConnectTimeout=10 \
    -o StrictHostKeyChecking=accept-new \
    -p "$(server_ssh_port "$server")" \
    "$(server_ssh_user "$server")@$(server_host "$server")" "$@"
}

remote_capture() {
  local server="$1" cmd="$2"
  ssh_batch "$server" "$cmd"
}

remote_sudo_script() {
  local server="$1" script="$2"; shift 2
  local args="" arg
  for arg in "$@"; do
    args+=" $(printf '%q' "$arg")"
  done
  local b64
  b64="$(base64 -w0 "$script")"
  local remote_cmd="printf '%s' '$b64' | base64 -d | sudo bash -s --$args"
  if [[ "$DRY_RUN" == "1" ]]; then
    log "DRY-RUN: ssh -t $(server_ssh_user "$server")@$(server_host "$server") '<remote script> $args'"
    return 0
  fi
  ssh_tty "$server" "$remote_cmd"
}

LAST_OUT=""

run_local_sudo_script() {
  local script="$1"; shift
  LAST_OUT="$WORK_TMP/wg-home-$TIMESTAMP-local-$(basename "$script").out"
  ( umask 077; : > "$LAST_OUT" )
  sudo bash -s -- "$@" < "$script" | tee -a "$LOG_FILE" "$LAST_OUT"
}

remote_run() {
  local server="$1" script="$2"; shift 2
  LAST_OUT="$WORK_TMP/wg-home-$TIMESTAMP-$server-$(basename "$script").out"
  ( umask 077; : > "$LAST_OUT" )
  remote_sudo_script "$server" "$script" "$@" | tee -a "$LOG_FILE" "$LAST_OUT"
}

ssh_test() {
  local server="$1"
  ssh_batch "$server" true >/dev/null 2>&1
}

ensure_ssh_key() {
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  if [[ ! -f "$SSH_KEY" ]]; then
    if [[ "$DRY_RUN" == "1" ]]; then
      log "DRY-RUN: ssh-keygen -t ed25519 -f $SSH_KEY -N '' -C zheka@$(hostname)"
      return 0
    fi
    info "Generating SSH key $SSH_KEY"
    ssh-keygen -t ed25519 -f "$SSH_KEY" -N "" -C "zheka@$(hostname)"
  fi
  if [[ ! -f "$SSH_KEY.pub" ]]; then
    ssh-keygen -y -f "$SSH_KEY" > "$SSH_KEY.pub"
  fi
  chmod 600 "$SSH_KEY"
  chmod 644 "$SSH_KEY.pub"
}

ensure_ssh_config() {
  local server="$1" alias="$server"
  local cfg="$HOME/.ssh/config"
  local begin="# BEGIN wg-home: $alias"
  local end="# END wg-home: $alias"
  mkdir -p "$HOME/.ssh"
  touch "$cfg"
  chmod 600 "$cfg"
  if grep -qE "^Host[[:space:]]+$alias([[:space:]]|$)" "$cfg"; then
    info "SSH config already has Host $alias; leaving it alone"
    return 0
  fi
  [[ "$DRY_RUN" == "1" ]] && { log "DRY-RUN: append Host $alias to $cfg"; return 0; }
  {
    printf '\n%s\n' "$begin"
    printf 'Host %s\n' "$alias"
    printf '  HostName %s\n' "$(server_host "$server")"
    printf '  User %s\n' "$(server_ssh_user "$server")"
    printf '  Port %s\n' "$(server_ssh_port "$server")"
    printf '  IdentityFile %s\n' "$SSH_KEY"
    printf '  IdentitiesOnly yes\n'
    printf '%s\n' "$end"
  } >> "$cfg"
  ok "added Host $alias to $cfg"
}

install_ssh_key() {
  local server="$1"
  local user host port pub_q remote_cmd
  user="$(server_ssh_user "$server")"
  host="$(server_host "$server")"
  port="$(server_ssh_port "$server")"
  pub_q="$(printf '%q' "$(cat "$SSH_KEY.pub")")"

  # sshd's StrictModes ignores authorized_keys when ~ or ~/.ssh is
  # group/world-writable. ssh-copy-id only appends the key, so fix the
  # directory modes here as part of the install.
  remote_cmd="set -eu
umask 077
mkdir -p \"\$HOME/.ssh\"
chmod 700 \"\$HOME/.ssh\"
touch \"\$HOME/.ssh/authorized_keys\"
chmod 600 \"\$HOME/.ssh/authorized_keys\"
if ! chmod go-w \"\$HOME\" 2>/dev/null; then
  echo 'WARN: could not remove group/other write from \$HOME' >&2
fi
key=$pub_q
key_id=\$(printf '%s\n' \"\$key\" | awk '{print \$1\" \"\$2}')
if ! awk -v id=\"\$key_id\" '(\$1\" \"\$2) == id { found=1 } END { exit !found }' \"\$HOME/.ssh/authorized_keys\"; then
  printf '%s\n' \"\$key\" >> \"\$HOME/.ssh/authorized_keys\"
fi
if grep -RqsE '^[[:space:]]*AuthorizedKeysFile[[:space:]]+' /etc/ssh/sshd_config /etc/ssh/sshd_config.d 2>/dev/null; then
  echo 'WARN: non-default AuthorizedKeysFile found; check: sudo sshd -T | grep authorizedkeysfile' >&2
fi
echo 'Installed key:'
ssh-keygen -lf \"\$HOME/.ssh/authorized_keys\" 2>/dev/null || true"

  ssh -p "$port" -o StrictHostKeyChecking=accept-new "$user@$host" "$remote_cmd"
}

bootstrap_server() {
  local server="$1"
  local user host
  user="$(server_ssh_user "$server")"
  host="$(server_host "$server")"
  if ssh_test "$server"; then
    ok "SSH key already works for $user@$host"
  else
    info "Installing SSH key on $user@$host (you will be asked for the password)"
    if [[ "$DRY_RUN" == "1" ]]; then
      log "DRY-RUN: install key and normalize ~/.ssh permissions on $user@$host"
    else
      install_ssh_key "$server"
    fi
  fi
  ensure_ssh_config "$server"
  if [[ "$DRY_RUN" != "1" ]]; then
    ssh_test "$server" || die "SSH key still does not work for $user@$host; run: ssh -t $user@$host 'sudo bash -s' < $REPO_DIR/diag-ssh.sh"
    ok "SSH ready: $user@$host"
  fi
}

check_server_reachable() {
  local server="$1"
  ssh_test "$server" || die "SSH not ready for $(server_label "$server"); run: ./wg-home bootstrap --client $CLIENT"
}

validate_all() {
  load_servers
  load_client
  require_cmd ssh
  require_cmd ping
  require_cmd base64
  require_cmd sudo
  if [[ "$DRY_RUN" != "1" ]]; then
    [[ -f "$SSH_KEY" ]] || die "SSH key missing: $SSH_KEY (run bootstrap)"
  fi
  local s
  for s in $(selected_servers); do
    server_host "$s" >/dev/null
    server_wg_ip "$s" >/dev/null
    client_wg_ip "$s" >/dev/null
  done
}
