#!/usr/bin/env bash
set -euo pipefail

install -Dm644 "$SCRIPT_DIR/configs/etc/modprobe.d/blacklist-common.conf" \
  /etc/modprobe.d/blacklist-common.conf

if [[ "$PROFILE" == "desktop" ]]; then
  echo "==> [02] Installing Desktop profile (P6T Deluxe + 7950GT + mvsas)..."
  DEBIAN_FRONTEND=noninteractive apt-get install -y $(read_pkg_list "$SCRIPT_DIR/packages/profile-desktop.list")

  # Set power-saving governor on acpi-cpufreq (LGA1366 Nehalem)
  cat <<'EOF' > /etc/systemd/system/cpupower-powersave.service
[Unit]
Description=Set CPU governor to powersave
ConditionPathExists=/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor

[Service]
Type=oneshot
ExecStart=-/usr/bin/cpupower frequency-set -g powersave
EOF
  systemctl enable --now cpupower-powersave.service || true

  # Verify Marvell SAS module
  modprobe mvsas || true
  echo "    Marvell SAS status: $(lsmod | grep -w mvsas || echo 'not active / check BIOS')"
else
  echo "==> [02] Installing Laptop profile (ThinkPad T420 + TLP + Intel modesetting)..."
  DEBIAN_FRONTEND=noninteractive apt-get install -y $(read_pkg_list "$SCRIPT_DIR/packages/profile-laptop.list")

  install -Dm644 "$SCRIPT_DIR/configs/etc/modprobe.d/blacklist-laptop.conf" \
    /etc/modprobe.d/blacklist-laptop.conf
  install -Dm644 "$SCRIPT_DIR/configs/etc/X11/xorg.conf.d/20-intel-modesetting.conf" \
    /etc/X11/xorg.conf.d/20-intel-modesetting.conf
  install -Dm644 "$SCRIPT_DIR/configs/etc/tlp.d/01-t420-powersave.conf" \
    /etc/tlp.d/01-t420-powersave.conf

  # tlp.service and tlp-pd.service are enabled/started by their packages;
  # tlp start applies the configuration that was just installed.
  tlp start || echo "WARN: tlp start failed; settings will apply on reboot."
  systemctl mask systemd-rfkill.service systemd-rfkill.socket
fi

# initramfs is regenerated once at the end of setup.sh, after the profile
# firmware and module blacklist changes are installed.
