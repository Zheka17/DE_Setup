#!/usr/bin/env bash
# Toggle CUPS printing (Samsung SCX-3200 via printer-driver-splix).
#
# Default state after setup (module 06): the whole CUPS stack is masked
# (cups.socket, cups.service, cups-browsed.service) because no printing
# is expected for months; masking the socket also prevents socket
# activation from reviving cupsd on demand.  The packages stay installed.
#
#   enable   unmask cups.socket/cups.service and enable --now cups.socket
#            (cupsd then starts on demand via socket activation).
#            First time only: add the printer at http://localhost:631
#            (Administration -> Add Printer, driver SpliX SCX-3200).
#   disable  stop cups.socket and mask cups.socket/cups.service/
#            cups-browsed.service again.
#   status   print is-enabled/is-active state of the CUPS units.
#   (no arg) toggle based on the current state of cups.socket.
#
# The enable/disable state persists across reboots (unlike the
# bluetooth session toggle); toggle back to return to masked.
# Privileged commands go through pkexec (graphical polkit prompt on the
# desktop); run the script as root to skip pkexec.
#
# Scanning is separate (SANE, see toggle-scanning.sh) and is not
# affected by this toggle.
set -u

run_root() {
  if [[ $EUID -eq 0 ]]; then
    "$@"
  else
    pkexec "$@"
  fi
}

notify() {
  # $1 = summary, $2 = body; desktop notification if available, plus echo.
  if command -v notify-send >/dev/null 2>&1; then
    notify-send -i printer "$1" "$2" 2>/dev/null || true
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

socket_state() {
  unit_enabled cups.socket
}

print_status() {
  echo "cups.socket:       $(unit_enabled cups.socket) ($(unit_active cups.socket))"
  echo "cups.service:      $(unit_enabled cups.service)"
  echo "cups-browsed:      $(unit_enabled cups-browsed.service)"
}

enable_printing() {
  run_root systemctl unmask cups.socket cups.service
  run_root systemctl enable --now cups.socket
  notify "Printing Enabled" \
    "CUPS socket is active (cupsd starts on demand). If the SCX-3200 is not added yet, open http://localhost:631 -> Administration -> Add Printer."
}

disable_printing() {
  # Stop first: masking a running socket unit would not stop it.
  run_root systemctl stop cups.socket 2>/dev/null || true
  run_root systemctl mask cups.socket cups.service cups-browsed.service
  notify "Printing Disabled" \
    "CUPS stack masked again (packages stay installed; scanning unaffected)."
}

case "${1:-toggle}" in
  enable|on)
    enable_printing
    ;;
  disable|off)
    disable_printing
    ;;
  status)
    print_status
    ;;
  toggle|"")
    if [[ "$(socket_state)" == "masked" ]]; then
      enable_printing
    else
      disable_printing
    fi
    ;;
  *)
    echo "Usage: $0 [toggle|enable|on|disable|off|status]" >&2
    exit 2
    ;;
esac
