#!/bin/bash
# Power off unused T420 devices.  Installed as
# /usr/local/lib/t420-unused-devices-off.sh and run by
# t420-unused-devices-off.service (boot), a udev rule (WWAN re-plug/resume)
# and /etc/systemd/system-sleep/t420-unused-devices-off (post-resume).
#
# Why this exists: TLP's rfkill settings alone did NOT keep the Sierra
# WWAN card off - rfkill showed tpacpi_wwan_sw unblocked and the card
# stayed enumerated on USB drawing power in Powertop.  So, belt and braces:
#   1. rfkill-block wwan + bluetooth (thinkpad_acpi EC power switches)
#   2. USB-unbind the Sierra MC8355 (1199:9013) so it stops enumerating
#   3. unload its drivers (also blacklisted in modprobe.d/blacklist-laptop)
#   4. runtime-PM 'auto' for the Ricoh SD/FireWire PCIe functions
#      (their drivers are blacklisted too, so this is a no-op safeguard)
#
# Re-enable WWAN for the current session with ~/.local/bin/toggle-wwan.sh,
# which creates /run/t420-wwan-enabled first; this helper then leaves the
# card alone.  /run is cleared on reboot, restoring the default-off state.
set -u

MODPROBE=$(command -v modprobe || echo /usr/sbin/modprobe)
RFKILL=/usr/sbin/rfkill
SENTINEL_WWAN=/run/t420-wwan-enabled
SENTINEL_BT=/run/t420-bluetooth-enabled

rfkill_set() { # <type> <block|unblock>
  local type=$1 action=$2
  if [[ -x $RFKILL ]]; then
    "$RFKILL" "$action" "$type" 2>/dev/null || true
    return 0
  fi
  # Fallback without the rfkill(8) binary: write the sysfs state directly
  # (0 = soft-blocked, 1 = unblocked) for every switch of this type.
  local state=1
  [[ $action == block ]] && state=0
  local d
  for d in /sys/class/rfkill/rfkill*; do
    [[ -r $d/type && $(cat "$d/type") == "$type" ]] || continue
    printf '%s' "$state" > "$d/state" 2>/dev/null || true
  done
}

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

# --- WWAN (Sierra MC8355) ---------------------------------------------------
if [[ -e $SENTINEL_WWAN ]]; then
  rfkill_set wwan unblock
else
  rfkill_set wwan block
  dev=$(find_sierra || true)
  if [[ -n ${dev:-} ]]; then
    printf 'auto' > "$dev/power/control" 2>/dev/null || true
    printf '%s' "$(basename "$dev")" > /sys/bus/usb/drivers/usb/unbind 2>/dev/null || true
  fi
  for m in qmi_wwan qcserial usb_wwan; do
    "$MODPROBE" -r "$m" 2>/dev/null || true
  done
fi

# --- Bluetooth radio ---------------------------------------------------------
# bluetooth.service is masked by the setup; this covers the radio itself
# if anything unmasked/unblocked it (suspend/resume, NetworkManager, ...).
if [[ -e $SENTINEL_BT ]]; then
  rfkill_set bluetooth unblock
else
  rfkill_set bluetooth block
fi

# --- Ricoh SD / FireWire PCIe functions: allow runtime PM --------------------
for d in /sys/bus/pci/devices/*; do
  [[ -r $d/vendor && -r $d/device ]] || continue
  case "$(cat "$d/vendor"):$(cat "$d/device")" in
    0x1180:0xe823|0x1180:0xe832) # SDXC host / IEEE 1394 controller
      printf 'auto' > "$d/power/control" 2>/dev/null || true
      ;;
  esac
done

exit 0
