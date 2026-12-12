#!/usr/bin/env bash
# Toggle the OpenSSH server (sshd) for occasional LAN transfers
# (DT <-> NB via ssh/sftp/rsync, see also the sftp:// gvfs backend in
# Thunar).
#
# Default state after setup (module 06): ssh.service (and ssh.socket
# where shipped) is masked, so no sshd listener idles in memory just in
# case.  The packages stay installed (openssh-server in base.list).
#
#   enable   unmask and enable --now the activation unit (ssh.socket
#            where the distro ships socket activation, else
#            ssh.service).  Stock Debian password auth stays on (see
#            the sshd drop-in deployed by module 05, which only pins
#            PermitRootLogin=no), so the first login from the peer
#            machine works and ssh-copy-id can provision keys; switch
#            to key-only afterwards if desired by editing the drop-in.
#   disable  stop and mask the unit(s) again.
#   status   print is-enabled/is-active state.
#   (no arg) toggle based on the current state.
#
# The enable/disable state persists across reboots (like printing);
# toggle back to return to masked.
#
# Privilege handling mirrors toggle-printing.sh: one pkexec elevation
# for the privileged half (RESULT= token on stdout), notifications in
# the user instance.  Running directly as root via sudo also works.
set -u

notify() {
  # $1 = summary, $2 = body; desktop notification if available, plus echo.
  if command -v notify-send >/dev/null 2>&1; then
    notify-send -i network-wired "$1" "$2" 2>/dev/null || true
  fi
  echo "$1: $2"
}

# systemctl is-enabled/is-active print a state but exit nonzero for
# masked/inactive, so capture with || true and substitute "unknown"
# only when nothing was printed.
unit_enabled() {
  local state
  state=$(systemctl is-enabled "$1" 2>/dev/null || true)
  echo "${state:-unknown}"
}

unit_active() {
  local state
  state=$(systemctl is-active "$1" 2>/dev/null || true)
  echo "${state:-unknown}"
}

socket_exists() {
  systemctl list-unit-files ssh.socket --no-legend 2>/dev/null \
    | grep -q '^ssh\.socket'
}

# The unit that decides the toggle state: socket activation where
# shipped, otherwise the service.
primary_unit() {
  if socket_exists; then echo ssh.socket; else echo ssh.service; fi
}

print_status() {
  echo "ssh.service: $(unit_enabled ssh.service) ($(unit_active ssh.service))"
  if socket_exists; then
    echo "ssh.socket:  $(unit_enabled ssh.socket) ($(unit_active ssh.socket))"
  fi
}

# ---- privileged halves (run as root; report via RESULT= token) ----

enable_privileged() {
  if socket_exists; then
    systemctl unmask ssh.socket 2>/dev/null || true
    systemctl enable --now ssh.socket
    # Socket activation owns the listener; a simultaneously enabled
    # ssh.service would fail to bind.
    systemctl disable ssh.service 2>/dev/null || true
  else
    systemctl unmask ssh.service 2>/dev/null || true
    systemctl enable --now ssh.service
  fi
  echo "RESULT=ENABLED"
}

disable_privileged() {
  # Stop first: masking a running unit would not stop it.
  systemctl stop ssh.socket ssh.service 2>/dev/null || true
  systemctl mask ssh.service 2>/dev/null || true
  if socket_exists; then
    systemctl mask ssh.socket 2>/dev/null || true
  fi
  echo "RESULT=DISABLED"
}

# ---- user-side result handling (notifications) ----

report_result() {
  # $1 = effective action (enable/disable), $2 = RESULT= token
  case "$1/$2" in
    enable/ENABLED)
      notify "SSH Server Enabled" \
        "sshd is listening ($(primary_unit)); LAN ssh/sftp/rsync to this machine now works."
      ;;
    disable/DISABLED)
      notify "SSH Server Disabled" \
        "sshd masked again (packages stay installed)."
      ;;
    *)
      notify "SSH toggle failed" \
        "Unexpected result '$2' for action '$1' (check '$0 status')."
      return 1
      ;;
  esac
}

# Resolve toggle -> effective enable/disable from the current state.
effective_action() {
  case "${1:-toggle}" in
    enable|on)     echo enable ;;
    disable|off)   echo disable ;;
    toggle|"")     [[ "$(unit_enabled "$(primary_unit)")" == "masked" ]] && echo enable || echo disable ;;
  esac
}

# ---- entry point ----

if [[ ${1:-} == --as-root ]]; then
  # Privileged instance (via pkexec below, or sudo).  Only stdout
  # RESULT= line is consumed by the caller; human-readable systemctl
  # output still goes to our stdout and is shown as-is.
  if [[ $EUID -ne 0 ]]; then
    echo "error: --as-root given but not running as root" >&2
    exit 1
  fi
  shift
  case "${1:-toggle}" in
    enable|disable)
      "${1}_privileged"
      ;;
    *)
      echo "error: --as-root expects enable|disable" >&2
      exit 2
      ;;
  esac
  exit 0
fi

case "${1:-toggle}" in
  status)
    print_status
    exit 0
    ;;
  enable|on|disable|off|toggle|"")
    ;;
  *)
    echo "Usage: $0 [toggle|enable|on|disable|off|status]" >&2
    exit 2
    ;;
esac

ACTION=$(effective_action "${1:-toggle}")

if [[ $EUID -eq 0 ]]; then
  # Direct root invocation: privileged half, then report in-process
  # (notify-send as root normally has no session bus; the echo in
  # notify() still shows on the terminal).
  RESULT=$("${ACTION}_privileged" | sed -n 's/^RESULT=//p' | tail -n 1)
  report_result "$ACTION" "$RESULT"
  exit $?
fi

# Normal desktop invocation: ONE pkexec elevation for the whole
# privileged half; notifications stay in this user instance.
SELF=$(readlink -f "$0")
OUT=$(pkexec "$SELF" --as-root "$ACTION")
PKRC=$?
# Show the privileged half's human-readable output (minus RESULT=).
printf '%s\n' "$OUT" | grep -v '^RESULT=' || true
if [[ $PKRC -ne 0 ]]; then
  notify "SSH toggle failed" \
    "Elevation was cancelled or failed (exit $PKRC); no changes were reported. Run '$0 status' to check the state."
  exit "$PKRC"
fi
RESULT=$(printf '%s\n' "$OUT" | sed -n 's/^RESULT=//p' | tail -n 1)
report_result "$ACTION" "$RESULT"
