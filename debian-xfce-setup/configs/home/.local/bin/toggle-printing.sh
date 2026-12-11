#!/usr/bin/env bash
# Toggle CUPS printing (Samsung SCX-3200 via printer-driver-splix).
#
# Default state after setup (module 06): the whole CUPS stack is masked
# (cups.socket, cups.service, cups-browsed.service) because no printing
# is expected for months; masking the socket also prevents socket
# activation from reviving cupsd on demand.  The packages stay installed.
#
#   enable   unmask cups.socket/cups.service and enable --now cups.socket
#            (cupsd then starts on demand via socket activation), wait
#            for the scheduler, then set the printer up completely:
#            detect the Samsung SCX-3200 over USB (lpinfo -v), register
#            the SCX-3200 queue with the SpliX driver (lpadmin -m from
#            lpinfo -m) if absent, make it the default printer, and
#            (in the calling user instance, see below) print CUPS' test
#            page.  Later enables just re-enable the existing queue
#            (no test page).  If no printer is detected, CUPS is still
#            enabled and the queue is created on a later enable once it
#            is attached.
#   disable  stop cups.socket and mask cups.socket/cups.service/
#            cups-browsed.service again.  The queue configuration in
#            /etc/cups/printers.conf is kept for the next enable.
#   status   print is-enabled/is-active state of the CUPS units.
#   (no arg) toggle based on the current state of cups.socket.
#
# The enable/disable state persists across reboots (unlike the
# bluetooth session toggle); toggle back to return to masked.
#
# Privilege handling -- ONE polkit prompt per toggle, notifications
# intact: for enable/disable this script re-runs its privileged half
# once via "pkexec toggle-printing.sh --as-root <action>".  That root
# instance performs all systemctl/lpadmin steps and reports the
# outcome back on stdout as a final "RESULT=<token>" line; the
# unprivileged calling instance then shows the desktop notification
# and submits the test page (as the invoking user).  Notifications
# must stay in the user instance: as root there is no user D-Bus
# session bus, so notify-send there silently goes nowhere.
# (status needs no privilege and never prompts.  Running the script
# directly as root via sudo also works and skips pkexec.)
#
# Scanning is separate (SANE, see toggle-scanning.sh) and is not
# affected by this toggle.
set -u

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

# ---- privileged halves (run as root; report via RESULT= token) ----

enable_privileged() {
  systemctl unmask cups.socket cups.service
  systemctl enable --now cups.socket

  # Wait a few seconds for the scheduler to answer (socket activation
  # starts cupsd on the first connection).
  local _try
  for _try in 1 2 3 4 5 6 7 8 9 10; do
    lpstat -r 2>/dev/null | grep -q running && break
    sleep 1
  done

  # Queue already registered (kept in /etc/cups/printers.conf while
  # masked): just enable/accept it again.
  if lpstat -p SCX-3200 >/dev/null 2>&1; then
    /usr/sbin/lpadmin -E -p SCX-3200
    echo "RESULT=EXISTS"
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
    echo "RESULT=NO_DEVICE"
    return
  fi

  # SpliX model string for the SCX-3200; fall back to the verified
  # literal if the model lookup comes up empty.
  model=$(timeout 60 /usr/sbin/lpinfo -m 2>/dev/null \
          | grep -i 'SCX-3200' | head -n 1 | awk '{print $1}')
  model=${model:-drv:///splix-samsung.drv/scx3200.ppd}

  if ! /usr/sbin/lpadmin -p SCX-3200 -E -v "$uri" -m "$model"; then
    echo "RESULT=FAILED"
    return
  fi
  /usr/sbin/lpadmin -d SCX-3200
  echo "RESULT=CREATED"
}

disable_privileged() {
  # Stop first: masking a running socket unit would not stop it.
  systemctl stop cups.socket 2>/dev/null || true
  systemctl mask cups.socket cups.service cups-browsed.service
  echo "RESULT=DISABLED"
}

# ---- user-side result handling (notifications, test page) ----

report_result() {
  # $1 = effective action (enable/disable), $2 = RESULT= token
  case "$1/$2" in
    enable/CREATED)
      # Test page only on first creation, so later toggles don't
      # waste paper.  Submitted as the invoking user.
      if [[ -f /usr/share/cups/data/default-testpage.pdf ]]; then
        lp -d SCX-3200 /usr/share/cups/data/default-testpage.pdf >/dev/null 2>&1 || true
      fi
      notify "Printing Enabled" \
        "SCX-3200 queue created (SpliX, default printer) and test page sent."
      ;;
    enable/EXISTS)
      notify "Printing Enabled" "SCX-3200 queue re-enabled."
      ;;
    enable/NO_DEVICE)
      notify "Printing Enabled (no printer found)" \
        "CUPS is on, but no Samsung USB printer was detected. Attach/power the SCX-3200 and run enable again."
      ;;
    enable/FAILED)
      notify "Printing Enabled (queue failed)" \
        "CUPS is on, but creating the SCX-3200 queue failed; see journalctl/syslog or add it at http://localhost:631."
      ;;
    disable/DISABLED)
      notify "Printing Disabled" \
        "CUPS stack masked again (packages stay installed; scanning unaffected)."
      ;;
    *)
      notify "Printing toggle failed" \
        "Unexpected result '$2' for action '$1' (any changes were rolled into the CUPS state shown by 'status')."
      return 1
      ;;
  esac
}

# Resolve toggle -> effective enable/disable from the current state.
effective_action() {
  case "${1:-toggle}" in
    enable|on)     echo enable ;;
    disable|off)   echo disable ;;
    toggle|"")     [[ "$(socket_state)" == "masked" ]] && echo enable || echo disable ;;
  esac
}

# ---- entry point ----

if [[ ${1:-} == --as-root ]]; then
  # Privileged instance (via pkexec below, or sudo).  Only stdout
  # RESULT= line is consumed by the caller; human-readable systemctl/
  # lpadmin output still goes to our stdout and is shown as-is.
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
# privileged half; notifications/test page stay in this user instance.
SELF=$(readlink -f "$0")
OUT=$(pkexec "$SELF" --as-root "$ACTION")
PKRC=$?
# Show the privileged half's human-readable output (minus RESULT=).
printf '%s\n' "$OUT" | grep -v '^RESULT=' || true
if [[ $PKRC -ne 0 ]]; then
  notify "Printing toggle failed" \
    "Elevation was cancelled or failed (exit $PKRC); no changes were reported. Run '$0 status' to check the state."
  exit "$PKRC"
fi
RESULT=$(printf '%s\n' "$OUT" | sed -n 's/^RESULT=//p' | tail -n 1)
report_result "$ACTION" "$RESULT"
