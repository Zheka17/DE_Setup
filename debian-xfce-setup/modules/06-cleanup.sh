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

# xfce4-screensaver: screen lock is disabled everywhere (power manager's
# lock-screen-suspend-hibernate=false), so the screensaver's only remaining
# job - blanking after idle - duplicates xfce4-power-manager's DPMS
# sleep/off timings.  Purge it.  xfce4-session only Recommends it, and
# module 03 installs with --no-install-recommends, so a fresh setup never
# pulls it in; this handles images that brought it in anyway (verified
# with apt-get -s: purging removes nothing else).
if dpkg-query -W -f='${Status}' xfce4-screensaver 2>/dev/null | grep -q 'install ok installed'; then
  echo "==> [06] Removing xfce4-screensaver (DPMS is handled by xfce4-power-manager)..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y xfce4-screensaver
else
  echo "==> [06] xfce4-screensaver is not installed."
fi

# Firmware for hardware that is not present.  Task/live images and the
# pre-split firmware-linux-nonfree metapackage drag in blobs for every
# device family (dahdi = Digium/Asterisk telephony cards, qcom-dsp =
# Snapdragon, nvidia/amd/netronome/mediatek/... graphics and NICs).
# Both machines' hardware is known (T420; P6T Deluxe + Xeon X5650 +
# 7950GT under nouveau, Marvell NICs/SAS via in-kernel sky2/mvsas with
# no external blobs), and the firmware actually needed is installed
# explicitly by the profile/base lists.  This purge therefore applies
# to both profiles.  Intentionally NOT listed (keepers): firmware-iwlwifi
# (T420 Wi-Fi + Intel Bluetooth), firmware-intel-misc, intel-microcode.
FIRMWARE_PURGE_PKGS=(
  dahdi-firmware-nonfree atmel-firmware ezurio-qca-firmware
  firmware-amd-graphics firmware-ast firmware-ath9k-htc firmware-atheros
  firmware-bnx2 firmware-bnx2x firmware-brcm80211 firmware-cavium
  firmware-cirrus firmware-intel-graphics firmware-intel-sound
  firmware-ipw2x00 firmware-ivtv firmware-libertas firmware-linux
  firmware-linux-free firmware-linux-nonfree firmware-mediatek
  firmware-misc-nonfree firmware-myricom firmware-netronome
  firmware-netxen firmware-nvidia-graphics firmware-qcom-dsp
  firmware-qlogic firmware-realtek firmware-siano firmware-sof-signed
  firmware-zd1211
)
FIRMWARE_INSTALLED=()
for pkg in "${FIRMWARE_PURGE_PKGS[@]}"; do
  if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null \
      | grep -q 'install ok installed'; then
    FIRMWARE_INSTALLED+=("$pkg")
  fi
done
if [[ ${#FIRMWARE_INSTALLED[@]} -gt 0 ]]; then
  echo "==> [06] Removing firmware for absent hardware: ${FIRMWARE_INSTALLED[*]}"
  DEBIAN_FRONTEND=noninteractive apt-get purge -y "${FIRMWARE_INSTALLED[@]}"
else
  echo "==> [06] No extraneous firmware packages installed."
fi

# T420 Bluetooth is Intel (firmware-iwlwifi above); bluez-firmware only
# carries Broadcom/ST blobs, so drop it on the laptop.  The desktop
# profile installs it explicitly for Broadcom/ST dongles/cards if any.
if [[ "${PROFILE:-}" == "laptop" ]] && \
    dpkg-query -W -f='${Status}' bluez-firmware 2>/dev/null \
      | grep -q 'install ok installed'; then
  echo "==> [06] Removing bluez-firmware (Broadcom/ST only; T420 BT is Intel)..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y bluez-firmware
fi

# Task-recommended apps superseded by this setup: parole/quodlibet (mpv
# in apps.list), synaptic (aptitude/nala), and the xserver-xorg-video-all /
# -input-all metapackages (explicit drivers only: built-in modesetting +
# libinput on the laptop, nouveau + libinput on the desktop).  Purging the
# metapackages stops re-pulls; individual driver packages stay put.
TASK_APP_PKGS=(parole quodlibet synaptic xserver-xorg-video-all xserver-xorg-input-all)
TASK_APP_INSTALLED=()
for pkg in "${TASK_APP_PKGS[@]}"; do
  if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null \
      | grep -q 'install ok installed'; then
    TASK_APP_INSTALLED+=("$pkg")
  fi
done
if [[ ${#TASK_APP_INSTALLED[@]} -gt 0 ]]; then
  echo "==> [06] Removing task-recommended apps: ${TASK_APP_INSTALLED[*]}"
  DEBIAN_FRONTEND=noninteractive apt-get purge -y "${TASK_APP_INSTALLED[@]}"
else
  echo "==> [06] No task-recommended apps to remove."
fi

# The wireguard metapackage is redundant: wireguard-tools (base.list) is
# the userspace part and the kernel module is in-tree (CONFIG_WIREGUARD=m
# in linux-image-amd64, verified); the out-of-tree wireguard-dkms
# alternative is never needed on the testing kernel.  Purge the
# metapackage only - wireguard-tools stays.
if dpkg-query -W -f='${Status}' wireguard 2>/dev/null \
    | grep -q 'install ok installed'; then
  echo "==> [06] Removing wireguard metapackage (wireguard-tools + in-tree module stay)..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y wireguard
fi

# No printing expected for months: mask the whole CUPS stack (socket
# included, so socket activation cannot revive cupsd on demand).  The
# packages (cups + printer-driver-splix from apps.list for the Samsung
# SCX-3200) and any /etc/cups configuration stay installed.  Scanning
# via SANE (sane-utils + simple-scan, apps.list) talks to the device
# directly and does not involve CUPS at all, so it keeps working.
# Turn printing back on (printer attached and powered) with the
# Toggle Printing launcher / toggle-printing.sh (module 05), which
# does everything: unmask + enable the socket, detect the SCX-3200
# over USB, register the queue with the SpliX driver, set it default,
# and print a test page on first enable.  Manual equivalent:
#   sudo systemctl unmask cups.socket cups.service
#   sudo systemctl enable --now cups.socket
#   sudo /usr/sbin/lpadmin -p SCX-3200 -E -v <usb-uri> -m <splix-model>
# avahi-daemon is left alone (mDNS .local names, not printer-specific).
echo "==> [06] Masking CUPS printer stack (cups.socket/cups.service/cups-browsed)..."
for _u in cups-browsed.service cups.service cups.socket; do
  systemctl stop "$_u" 2>/dev/null || true
  systemctl mask "$_u" 2>/dev/null || true
done

# SSH server: installed (openssh-server in base.list) but masked by
# default, so no sshd listener idles in memory for the rare occasion it
# is wanted.  Enable on demand with the Toggle SSH launcher /
# toggle-ssh.sh (module 05), which unmasks and enables ssh.socket where
# shipped (socket activation), else ssh.service.  Manual equivalent:
#   sudo systemctl unmask ssh.service && sudo systemctl enable --now ssh
# Stock Debian password auth stays on while enabled (sshd drop-in from
# module 05 only pins PermitRootLogin=no), so ssh-copy-id provisioning
# from the peer machine works on first enable.
echo "==> [06] Masking SSH server (ssh.service/ssh.socket; toggle-ssh.sh to enable)..."
for _u in ssh.service ssh.socket; do
  systemctl stop "$_u" 2>/dev/null || true
  systemctl mask "$_u" 2>/dev/null || true
done

# The installer leaves almost everything marked manual (it writes no
# auto records), so autoremove alone cannot clean orphans.  Mark
# transitive dependencies of metapackages (task-*, xfce4, xorg) as auto
# now that the explicit purges above are done; the autoremove below then
# removes leftover libraries/backends.  Explicit purges remain necessary
# for task *recommends* (autoremove keeps those) and for firmware-*
# packages (APT::NeverAutoRemove firmware-linux.*).  minimize-manual
# prompts for confirmation and has no --yes option, so feed it a "y".
printf 'y\n' | apt-mark minimize-manual 2>/dev/null || true

# Remove libraries orphaned by the purges above (speech/braille backends).
DEBIAN_FRONTEND=noninteractive apt-get autoremove --purge -y

# The root partition on the T420 is small; do not leave downloaded .debs
# behind after a successful setup.
apt-get clean
