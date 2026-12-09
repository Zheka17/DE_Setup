#!/bin/bash
# Test hibernate (suspend-to-disk) and log the result to ~/hibernate-test.log.
# WARNING: if resume fails you will boot fresh and lose unsaved work -
# close other applications first.
set -u
LOG="$HOME/hibernate-test.log"
{
  echo "==== $(date '+%F %T %Z') hibernate test initiated ===="
  echo "Close other applications first if you have unsaved work."
} | tee -a "$LOG"
read -r -p "Press Enter to hibernate now (Ctrl+C to abort)... " _
echo "$(date '+%F %T %Z') going into hibernate" >> "$LOG"
sudo systemctl hibernate
rc=$?
echo "$(date '+%F %T %Z') resumed (systemctl hibernate exit=$rc)" >> "$LOG"
notify-send -i system-suspend "Hibernation test" "Resumed at $(date '+%T') (exit $rc). Log: $LOG" || true
echo "Resumed at $(date). Log: $LOG"
read -r -p "Press Enter to close... " _
