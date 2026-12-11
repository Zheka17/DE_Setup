#!/usr/bin/env bash
# Toggle CUPS printing (Samsung SCX-3200 via printer-driver-splix).
#
# Default state after setup (module 06): the whole CUPS stack is masked
# (cups.socket, cups.service, cups-browsed.service) because no printing
# is expected for months; masking the socket also prevents socket
# activation from reviving cupsd on demand.  The packages stay installed.
#
#   enable   unmask cups.socket/cups.service and enable --now cups.socket
#            (cupsd then starts on demand via socket activation), then
#            set the printer up completely: detect the Samsung SCX-3200
#            over USB (lpinfo -v), register the SCX-3200 queue with the
#            SpliX driver (lpadmin -m from lpinfo -m) if absent, make it
#            the default printer, and print CUPS' test page.  Later
#            enables just re-enable the existing queue (no test page).
#            If no printer is detected, CUPS is still enabled and the
#            queue is created on a later enable once it is attached.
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

  # Wait a few seconds for the scheduler to answer (socket activation
  # starts cupsd on the first connection).
  local _try
  for _try in 1 2 3 4 5 6 7 8 9 10; do
    lpstat -r 2>/dev/null | grep -q running && break
    sleep 1
  done

  # Queue already registered (kept in /etc/cups/printers.conf while
  # masked): just enable/accept it again, no test page.
  if lpstat -p SCX-3200 >/dev/null 2>&1; then
    run_root /usr/sbin/lpadmin -E -p SCX-3200
    notify "Printing Enabled" "SCX-3200 queue re-enabled."
    return
  fi

  # First setup: find the USB device URI.  lpinfo/lpadmin live in
  # /usr/sbin (not in a normal user's PATH), hence the full paths.
  # Timeouts guard against a wedged/printer-error state hanging USB
  # enumeration (seen with this model on a red-LED error).
  local uri model
  uri=$(timeout 30 /usr/sbin/lpinfo -v 2>/dev/null \
        | grep -i '^direct usb://Samsung' | head -n 1 | awk '{print $2}')
  if [[ -z $uri ]]; then
    notify "Printing Enabled (no printer found)" \
      "CUPS is on, but no Samsung USB printer was detected. Attach/power the SCX-3200 and run enable again."
    return
  fi

  # SpliX model string for the SCX-3200; fall back to the verified
  # literal if the model lookup comes up empty.
  model=$(timeout 60 /usr/sbin/lpinfo -m 2>/dev/null \
          | grep -i 'SCX-3200' | head -n 1 | awk '{print $1}')
  model=${model:-drv:///splix-samsung.drv/scx3200.ppd}

  if ! run_root /usr/sbin/lpadmin -p SCX-3200 -E -v "$uri" -m "$model"; then
    notify "Printing Enabled (queue failed)" \
      "CUPS is on, but creating the SCX-3200 queue failed; see journalctl/syslog or add it at http://localhost:631."
    return
  fi
  run_root /usr/sbin/lpadmin -d SCX-3200

  # Test page only on first creation, so later toggles don't waste paper.
  if [[ -f /usr/share/cups/data/default-testpage.pdf ]]; then
    lp -d SCX-3200 /usr/share/cups/data/default-testpage.pdf >/dev/null 2>&1 || true
  fi
  notify "Printing Enabled" \
    "SCX-3200 queue created (SpliX, default printer) and test page sent."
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
