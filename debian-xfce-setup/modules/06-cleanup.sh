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

# The Debian XFCE task recommends LibreOffice and Firefox ESR.  This setup
# installs OnlyOffice and Mozilla Firefox instead, so remove the redundant
# packages when a task-based install pulled them in.
if dpkg-query -W -f='${Package} ${Status}\n' 'libreoffice*' 2>/dev/null \
    | grep -q 'install ok installed'; then
  echo "==> [06] Removing LibreOffice (OnlyOffice is used instead)..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y 'libreoffice*'
else
  echo "==> [06] LibreOffice is not installed; nothing to remove."
fi

if dpkg-query -W -f='${Status}' firefox-esr 2>/dev/null \
    | grep -q 'install ok installed'; then
  echo "==> [06] Removing Firefox ESR (Mozilla Firefox is used instead)..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y firefox-esr
else
  echo "==> [06] Firefox ESR is not installed; nothing to remove."
fi

# Desktop tasks pull in Speech Dispatcher, Orca, and braille helpers.  Speech
# Dispatcher opens a dummy PulseAudio sink at login and can consume CPU even
# when accessibility is unused, so drop the whole background stack.  Keep
# at-spi2-core: GTK applications link against it.
A11Y_PKGS=(
  speech-dispatcher speech-dispatcher-audio-plugins speech-dispatcher-espeak-ng
  libspeechd2 libspeechd-module0 python3-speechd
  espeak-ng espeak-ng-data libespeak-ng1
  orca sound-icons
  brltty brltty-x11 brltty-speechd xbrlapi
  libbrlapi0.8 python3-brlapi python3-louis
)
A11Y_INSTALLED=()
for pkg in "${A11Y_PKGS[@]}"; do
  if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null \
      | grep -q 'install ok installed'; then
    A11Y_INSTALLED+=("$pkg")
  fi
done

if [[ ${#A11Y_INSTALLED[@]} -gt 0 ]]; then
  echo "==> [06] Removing accessibility/TTS packages:"
  printf '    %s\n' "${A11Y_INSTALLED[*]}"
  DEBIAN_FRONTEND=noninteractive apt-get purge -y "${A11Y_INSTALLED[@]}"
else
  echo "==> [06] Accessibility/TTS packages are not installed."
fi

# Remove libraries orphaned by the purges above (speech/braille backends).
DEBIAN_FRONTEND=noninteractive apt-get autoremove --purge -y

# The root partition on the T420 is small; do not leave downloaded .debs
# behind after a successful setup.
apt-get clean
