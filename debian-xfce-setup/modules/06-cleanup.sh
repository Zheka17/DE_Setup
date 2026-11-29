#!/usr/bin/env bash
set -euo pipefail

# Debian desktop/live images commonly pull in ntfs-3g through udisks2
# recommends.  The kernel's ntfs3 driver already handles NTFS, so remove the
# FUSE implementation explicitly instead of leaving it on the system.
if dpkg-query -W -f='${Status}' ntfs-3g 2>/dev/null | grep -q 'install ok installed'; then
  echo "==> [06] Removing ntfs-3g (kernel ntfs3 is used instead)..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y ntfs-3g
else
  echo "==> [06] ntfs-3g is not installed; nothing to remove."
fi

# IBus is pulled in by desktop/live images and by some GTK recommends.  This
# setup uses plain XKB layouts, so purge the daemon, engines, and library.
if dpkg-query -W -f='${Package} ${Status}\n' 'ibus*' libibus-1.0-5 2>/dev/null \
    | grep -q 'install ok installed'; then
  echo "==> [06] Removing IBus (XKB layouts are used instead)..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y 'ibus*' libibus-1.0-5
else
  echo "==> [06] IBus is not installed; nothing to remove."
fi
