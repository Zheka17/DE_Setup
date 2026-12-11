#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "Usage: sudo $0 --profile <desktop|laptop>"
}

if [[ "$EUID" -ne 0 ]]; then
  usage
  exit 1
fi

PROFILE=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile)
      if [[ $# -lt 2 ]]; then
        echo "Missing value for --profile" >&2
        usage
        exit 1
      fi
      PROFILE="$2"
      shift 2
      ;;
    --profile=*)
      PROFILE="${1#*=}"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      exit 1
      ;;
  esac
done

if [[ "$PROFILE" != "desktop" && "$PROFILE" != "laptop" ]]; then
  usage
  exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"

TARGET_USER="${SUDO_USER:-}"
if [[ -z "$TARGET_USER" ]]; then
  TARGET_USER="$(logname 2>/dev/null || true)"
fi
if [[ -z "$TARGET_USER" || "$TARGET_USER" == "root" ]]; then
  echo "Run this script with sudo as the desktop user (not directly as root)." >&2
  exit 1
fi

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)" || true
if [[ -z "$TARGET_HOME" || ! -d "$TARGET_HOME" ]]; then
  echo "Cannot determine the home directory of user '$TARGET_USER'." >&2
  exit 1
fi

export PROFILE SCRIPT_DIR TARGET_USER TARGET_HOME

# Unattended apt runs during setup.  apt-listbugs/apt-listchanges are not
# installed by this setup at all (module 06 purges them if a base image
# brought them in); the LISTBUGS/LISTCHANGES frontends below only guard
# against prompts from such a preinstalled copy during the setup itself.
export DEBIAN_FRONTEND=noninteractive
export APT_LISTBUGS_FRONTEND=none
export APT_LISTCHANGES_FRONTEND=none

# A local-time RTC (common on dual-boot machines) makes the clock jump
# backwards when NTP corrects it.  WireGuard then rejects handshakes until the
# old timestamp expires, so force UTC before any network work.
if command -v timedatectl >/dev/null 2>&1; then
  timedatectl set-local-rtc 0 2>/dev/null || \
    echo "WARN: could not switch the RTC to UTC" >&2
  timedatectl set-ntp true 2>/dev/null || true
fi

read_pkg_list() {
  grep -Ev '^[[:space:]]*(#|$)' "$1" | tr '\n' ' '
}
export -f read_pkg_list

echo "==> Starting Debian Testing setup: profile=$PROFILE, user=$TARGET_USER"

bash "$SCRIPT_DIR/modules/01-system-base.sh"
bash "$SCRIPT_DIR/modules/02-hardware-and-power.sh"
bash "$SCRIPT_DIR/modules/03-xfce-and-pipewire.sh"
bash "$SCRIPT_DIR/modules/04-apps.sh"
bash "$SCRIPT_DIR/modules/05-configs.sh"
bash "$SCRIPT_DIR/modules/06-cleanup.sh"

# Generate the initramfs once, after every module has finished changing
# firmware, module blacklists, and the hibernation resume configuration.
# Doing this per-module regenerates the same images repeatedly and is slow.
echo "==> Regenerating initramfs once for all installed kernels..."
update-initramfs -u -k all

# Installing resolvconf used to leave /etc/resolv.conf empty when
# NetworkManager was already running.  This setup keeps NetworkManager in
# charge of DNS and does not install resolvconf, so fail loudly if resolution
# is still broken at the end.
if ! getent hosts deb.debian.org >/dev/null 2>&1; then
  echo "WARN: DNS resolution failed; check /etc/resolv.conf and NetworkManager." >&2
fi

# Hardware inventory at the end, for verifying firmware/driver needs
# against the actual devices (module 06 purges firmware for hardware
# that is not present; compare this list with the keepers in the
# profile/base package lists and module 06 comments).
echo ""
echo "==> Hardware inventory (lspci -nnk; lsusb):"
if command -v lspci >/dev/null 2>&1; then
  lspci -nnk
else
  echo "    (lspci not installed)"
fi
if command -v lsusb >/dev/null 2>&1; then
  lsusb
else
  echo "    (lsusb not installed)"
fi

echo ""
echo "==> Done. Active swap & /tmp layout:"
swapon --show || true
findmnt --target /tmp

if [[ "${DE_SETUP_DEFER_REBOOT:-0}" == "1" ]]; then
  echo "==> Base setup complete; continuing with DE_Setup tasks."
else
  echo "==> Setup complete! Please reboot."
fi
