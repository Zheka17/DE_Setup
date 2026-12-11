#!/usr/bin/env bash
# Toggle scanning on the Samsung SCX-3200 (USB 04e8:3441) via SANE.
#
# SANE has no daemon to mask (saned is not used locally): scanimage and
# simple-scan talk to the device directly through a backend.  For this
# printer/scanner that backend is xerox_mfp, selected by a line in
# /etc/sane.d/xerox_mfp.conf:
#
#     usb 0x04e8 0x3441
#
# This toggle enables scanning by making that line active (uncommenting
# it, or appending it if missing) and disables scanning by commenting
# it out again.  Printing (CUPS + SpliX, see toggle-printing.sh) uses a
# separate path and is not affected in either state.
#
#   enable    activate the xerox_mfp entry; if the scanner is detected
#             (scanimage -L) and a graphical session is present, launch
#             simple-scan (pass --no-launch to skip the GUI launch).
#   disable   comment the xerox_mfp entry out (scanner disappears from
#             scanimage -L / simple-scan; device itself untouched).
#   status    backend state + whether scanimage detects the scanner.
#   (no arg)  toggle based on the current config state.
#
# The scanner must be USB-attached and powered for detection; with
# nothing attached, "enabled" only means the backend entry is active.
# Config edits go through pkexec (graphical polkit prompt on the
# desktop); run the script as root to skip pkexec.  Your user must be
# in the scanner group (the setup/installer adds the desktop user).
set -u

CONF=/etc/sane.d/xerox_mfp.conf
# Active (uncommented) xerox_mfp line for the SCX-3200 USB id.
ACTIVE_RE='^[[:space:]]*usb[[:space:]]+0x04e8[[:space:]]+0x3441'
COMMENTED_RE='^#[[:space:]]*usb[[:space:]]+0x04e8[[:space:]]+0x3441'

LAUNCH=1
ACTION=toggle
for arg in "$@"; do
  case "$arg" in
    --no-launch) LAUNCH=0 ;;
    enable|on|disable|off|status|toggle) ACTION="$arg" ;;
    *) echo "Usage: $0 [toggle|enable|on|disable|off|status] [--no-launch]" >&2; exit 2 ;;
  esac
done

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
    notify-send -i scanner-symbolic "$1" "$2" 2>/dev/null || true
  fi
  echo "$1: $2"
}

backend_enabled() {
  grep -Eq "$ACTIVE_RE" "$CONF" 2>/dev/null
}

device_detected() {
  command -v scanimage >/dev/null 2>&1 && \
    scanimage -L 2>/dev/null | grep -qi 'SCX-3200'
}

print_status() {
  if backend_enabled; then
    echo "SANE xerox_mfp backend (SCX-3200): enabled in $CONF"
  else
    echo "SANE xerox_mfp backend (SCX-3200): disabled in $CONF"
  fi
  if device_detected; then
    echo "Scanner detected: $(scanimage -L 2>/dev/null | grep -i 'SCX-3200' | head -1)"
  else
    echo "Scanner detected: no (SCX-3200 not attached/powered, or backend disabled)"
  fi
}

enable_scanning() {
  if ! backend_enabled; then
    if grep -Eq "$COMMENTED_RE" "$CONF" 2>/dev/null; then
      # Uncomment the existing SCX-3200 line in place.
      run_root sed -i -E \
        's|^#[[:space:]]*(usb[[:space:]]+0x04e8[[:space:]]+0x3441.*)$|\1|' "$CONF"
    else
      # No entry yet: append one (the backend ships without SCX-3200
      # on some versions, with it on others).
      run_root bash -c \
        "printf '\n#Samsung SCX-3200 (added by toggle-scanning.sh)\nusb 0x04e8 0x3441\n' >> '$CONF'"
    fi
  fi
  if device_detected; then
    notify "Scanning Enabled" "SCX-3200 detected via SANE xerox_mfp."
    # Launch the frontend so the desktop icon is a one-click scan.
    if [[ $LAUNCH -eq 1 && -n "${DISPLAY:-}" ]] && command -v simple-scan >/dev/null 2>&1; then
      (simple-scan >/dev/null 2>&1 &)
    fi
  else
    notify "Scanning Enabled" \
      "Backend entry active, but no SCX-3200 detected (not attached/powered?). Plug it in via USB and toggle again."
  fi
}

disable_scanning() {
  if backend_enabled; then
    run_root sed -i -E \
      's|^[[:space:]]*(usb[[:space:]]+0x04e8[[:space:]]+0x3441.*)$|#\1|' "$CONF"
  fi
  notify "Scanning Disabled" \
    "xerox_mfp entry commented out; the scanner no longer appears in simple-scan/scanimage. Printing is unaffected."
}

case "$ACTION" in
  enable|on)
    enable_scanning
    ;;
  disable|off)
    disable_scanning
    ;;
  status)
    print_status
    ;;
  toggle)
    if backend_enabled; then
      disable_scanning
    else
      enable_scanning
    fi
    ;;
esac
