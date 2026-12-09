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

# apt-listbugs/apt-listchanges are no longer installed by this setup; purge
# them if a desktop/live image brought them in (they only add apt prompts).
APT_HOOK_PKGS=()
for pkg in apt-listbugs apt-listchanges; do
  if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q 'install ok installed'; then
    APT_HOOK_PKGS+=("$pkg")
  fi
done
if [[ ${#APT_HOOK_PKGS[@]} -gt 0 ]]; then
  echo "==> [06] Removing apt hook packages: ${APT_HOOK_PKGS[*]}"
  DEBIAN_FRONTEND=noninteractive apt-get purge -y "${APT_HOOK_PKGS[@]}"
else
  echo "==> [06] apt-listbugs/apt-listchanges are not installed."
fi

# ModemManager: the Sierra WWAN card is deliberately unused (blacklisted in
# module 02), and NetworkManager only Recommends modemmanager - modules 03
# uses --no-install-recommends so it never arrives on a fresh setup.  Purge
# it if an image brought it in, but keep libmm-glib0: NetworkManager itself
# links against that library.
if dpkg-query -W -f='${Status}' modemmanager 2>/dev/null | grep -q 'install ok installed'; then
  echo "==> [06] Removing ModemManager (libmm-glib0 stays - NetworkManager needs it)..."
  systemctl stop ModemManager.service 2>/dev/null || true
  systemctl disable ModemManager.service 2>/dev/null || true
  DEBIAN_FRONTEND=noninteractive apt-get purge -y modemmanager
else
  echo "==> [06] ModemManager is not installed."
fi

# Duplicate PolicyKit authentication agents cause, at every login:
#   "XFCE PolicyKit Agent: GDBus.Error... authentication Agent already
#    exists for the given object"
# xfce-polkit (kept, see xfce-minimal.list) and mate-polkit both ship
# /etc/xdg/autostart entries with no effective desktop restriction between
# them.  The xfce4 metapackage only Recommends mate-polkit, so purging it
# does not remove XFCE (verified with apt-get -s).  Module 05 additionally
# hides the mate agent's autostart entry as a second line of defence.
if dpkg-query -W -f='${Package} ${Status}\n' mate-polkit mate-polkit-common 2>/dev/null \
    | grep -q 'install ok installed'; then
  echo "==> [06] Removing mate-polkit (duplicate PolicyKit agent; xfce-polkit is kept)..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y mate-polkit mate-polkit-common
else
  echo "==> [06] mate-polkit is not installed."
fi

# No printing expected in the near term: mask the CUPS stack so cupsd /
# cups-browsed don't start at boot (cups.socket activation would revive
# cupsd on demand, hence masking the socket too).  Packages and any
# /etc/cups configuration stay in place; bring printing back with:
#   sudo systemctl unmask cups.socket cups.service cups-browsed.service
#   sudo systemctl enable --now cups.socket cups-browsed.service
# avahi-daemon is left alone (mDNS .local names, not printer-specific).
echo "==> [06] Masking CUPS printer stack (cups.socket/cups.service/cups-browsed)..."
for _u in cups-browsed.service cups.service cups.socket; do
  systemctl stop "$_u" 2>/dev/null || true
  systemctl mask "$_u" 2>/dev/null || true
done

# Remove libraries orphaned by the purges above (speech/braille backends).
DEBIAN_FRONTEND=noninteractive apt-get autoremove --purge -y

# The root partition on the T420 is small; do not leave downloaded .debs
# behind after a successful setup.
apt-get clean
