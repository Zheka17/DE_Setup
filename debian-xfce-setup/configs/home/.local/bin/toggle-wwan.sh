#!/bin/bash
# Toggle the Sierra WWAN card for the current session.  By default it is
# rfkill-blocked, USB-unbound and its drivers blacklisted (see
# /usr/local/lib/t420-unused-devices-off.sh); enabling creates the
# /run sentinel FIRST so the boot/udev/sleep hooks do not immediately
# power it off again, then unblocks the radio and loads drivers explicitly
# (explicit modprobe bypasses the blacklist).
set -u
SENTINEL=/run/t420-wwan-enabled
MODPROBE=$(command -v modprobe || echo /usr/sbin/modprobe)
RFKILL=/usr/sbin/rfkill

find_sierra() {
  local d
  for d in /sys/bus/usb/devices/[0-9]*-[0-9]*; do
    [[ -r $d/idVendor && -r $d/idProduct ]] || continue
    if [[ $(cat "$d/idVendor") == 1199 && $(cat "$d/idProduct") == 9013 ]]; then
      printf '%s' "$d"
      return 0
    fi
  done
  return 1
}

if [[ -e $SENTINEL ]]; then
  sudo rm -f "$SENTINEL"
  sudo /usr/local/lib/t420-unused-devices-off.sh
  notify-send -i network-wireless-disconnected "WWAN Disabled" "Sierra card powered off."
else
  sudo touch "$SENTINEL"
  sudo "$RFKILL" unblock wwan
  # The EC needs a moment to power the mini-PCIe slot and enumerate USB.
  dev=""
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    dev=$(find_sierra || true)
    [[ -n $dev ]] && break
    sleep 1
  done
  if [[ -z $dev ]]; then
    sudo rm -f "$SENTINEL"
    notify-send -i dialog-error "WWAN Not Found" "Sierra card did not enumerate after rfkill unblock."
    exit 1
  fi
  sudo "$MODPROBE" qcserial qmi_wwan
  sudo sh -c "printf '%s' '$(basename "$dev")' > /sys/bus/usb/drivers/usb/bind"
  notify-send -i network-wireless "WWAN Enabled" "Sierra card is ready (NetworkManager may now see it)."
fi
