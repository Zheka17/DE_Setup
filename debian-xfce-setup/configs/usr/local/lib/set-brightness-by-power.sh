#!/bin/bash
# Set display brightness from the current power source.
# Called by /etc/udev/rules.d/99-t420-brightness.rules:
#   - on backlight device add (boot)
#   - on AC adapter online-state change (plug/unplug)
# Event-driven only - no daemon, no polling, negligible cost between events.
# Manual Fn/applet adjustments still work; they last until the next
# boot or AC plug/unplug event re-applies these percentages.
set -u

AC_PCT=90
BAT_PCT=70

# Read the Mains (AC adapter) online state, whatever its driver names it.
online=""
for ps in /sys/class/power_supply/*/type; do
  [[ -r $ps && $(cat "$ps") == Mains ]] || continue
  online=$(cat "$(dirname "$ps")/online" 2>/dev/null || echo "")
  break
done

if [[ $online == 1 ]]; then
  pct=$AC_PCT
else
  pct=$BAT_PCT
fi

for d in /sys/class/backlight/*/; do
  [[ -w ${d}brightness && -r ${d}max_brightness ]] || continue
  max=$(cat "${d}max_brightness")
  val=$(( (pct * max + 50) / 100 ))
  (( val < 1 )) && val=1
  (( val > max )) && val=max
  printf '%s' "$val" > "${d}brightness" 2>/dev/null || true
done

exit 0
