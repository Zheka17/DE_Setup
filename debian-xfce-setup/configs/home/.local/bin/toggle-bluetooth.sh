#!/bin/bash
# Toggle Bluetooth for the current session.  By default bluetooth.service
# is masked and the radio rfkill-blocked (setup module 02); enabling here
# unmasks/starts the service and unblocks the radio, disabling re-masks
# and stops it.  A reboot always restores the off-by-default state.
set -u
SENTINEL=/run/t420-bluetooth-enabled
RFKILL=/usr/sbin/rfkill

if [[ -e $SENTINEL ]]; then
  sudo systemctl disable --now bluetooth.service 2>/dev/null || true
  sudo systemctl mask bluetooth.service 2>/dev/null || true
  sudo systemctl stop blueman-mechanism.service 2>/dev/null || true
  sudo systemctl mask blueman-mechanism.service 2>/dev/null || true
  sudo "$RFKILL" block bluetooth 2>/dev/null || true
  pkill -f blueman-applet 2>/dev/null || true
  sudo rm -f "$SENTINEL"
  notify-send -i bluetooth-disabled "Bluetooth Disabled" "bluetooth.service masked again (until next toggle)."
else
  sudo touch "$SENTINEL"
  sudo systemctl unmask bluetooth.service
  sudo systemctl start bluetooth.service
  sudo systemctl unmask blueman-mechanism.service 2>/dev/null || true
  sudo "$RFKILL" unblock bluetooth
  if command -v blueman-applet >/dev/null 2>&1; then
    pgrep -f blueman-applet >/dev/null || (blueman-applet &)
  fi
  notify-send -i bluetooth-active "Bluetooth Enabled" "Radio unblocked for this session."
fi
