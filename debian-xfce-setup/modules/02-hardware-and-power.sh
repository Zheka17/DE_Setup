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

  # Lid close: suspend now, hibernate after 2h suspended (see the drop-in).
  # Works because xfce4-power-manager.xml sets logind-handle-lid-switch=true,
  # so xfpm no longer inhibits logind's lid handling.  Takes effect at the
  # next systemd-logind start (reboot); deliberately not restarted here.
  install -Dm644 "$SCRIPT_DIR/configs/etc/systemd/logind.conf.d/10-suspend-then-hibernate.conf" \
    /etc/systemd/logind.conf.d/10-suspend-then-hibernate.conf
  install -Dm644 "$SCRIPT_DIR/configs/etc/systemd/sleep.conf.d/10-suspend-then-hibernate.conf" \
    /etc/systemd/sleep.conf.d/10-suspend-then-hibernate.conf

  # --- Unused devices off (Sierra WWAN, Bluetooth radio, SD/FireWire) ---
  # blacklist-laptop.conf blocks the WWAN/FireWire/SD drivers; the service
  # additionally rfkill-blocks and USB-unbinds the Sierra card, because
  # TLP rfkill settings alone left it unblocked/enumerated.  The ExpressCard
  # slot cannot be blacklisted (it shares pcieport with Wi-Fi/Ethernet);
  # TLP's PCIe ASPM settings above minimise its draw instead.
  echo "==> [02] Installing unused-device power-off service (WWAN/Bluetooth/SD/FireWire)..."
  install -Dm755 "$SCRIPT_DIR/configs/usr/local/lib/t420-unused-devices-off.sh" \
    /usr/local/lib/t420-unused-devices-off.sh
  install -Dm644 "$SCRIPT_DIR/configs/etc/systemd/system/t420-unused-devices-off.service" \
    /etc/systemd/system/t420-unused-devices-off.service
  install -Dm644 "$SCRIPT_DIR/configs/etc/udev/rules.d/99-t420-wwan-off.rules" \
    /etc/udev/rules.d/99-t420-wwan-off.rules
  install -Dm755 "$SCRIPT_DIR/configs/etc/systemd/system-sleep/t420-unused-devices-off" \
    /etc/systemd/system-sleep/t420-unused-devices-off
  systemctl daemon-reload
  udevadm control --reload-rules 2>/dev/null || true

  # Display brightness by power source (BAT 70% / AC 90%) via udev events
  # only - no daemon.  TLP 1.10 dropped BRIGHTNESS_ON_AC/BAT, and xfpm
  # never applies a level at boot/switch (its brightness-on-* values are
  # idle-dimming timeouts, brightness-switch is the ACPI hotkey toggle).
  echo "==> [02] Installing brightness-by-power-source udev rule (BAT 70% / AC 90%)..."
  install -Dm755 "$SCRIPT_DIR/configs/usr/local/lib/set-brightness-by-power.sh" \
    /usr/local/lib/set-brightness-by-power.sh
  install -Dm644 "$SCRIPT_DIR/configs/etc/udev/rules.d/99-t420-brightness.rules" \
    /etc/udev/rules.d/99-t420-brightness.rules
  udevadm control --reload-rules 2>/dev/null || true
  # systemd-backlight would otherwise restore its saved value at boot and
  # race this rule; mask it for the T420's acpi_video0 device when present.
  if [[ -d /sys/class/backlight/acpi_video0 ]]; then
    systemctl mask 'systemd-backlight@acpi_video0' || true
  fi
  /usr/local/lib/set-brightness-by-power.sh || true

  # Bluetooth is off by default: mask the service entirely (stronger than
  # rfkill alone).  ~/.local/bin/toggle-bluetooth.sh unmasks/starts it and
  # unblocks the radio for one session; a reboot restores the masked state.
  # blueman's tray applet is additionally not autostarted (module 05).
  systemctl disable --now bluetooth.service 2>/dev/null || true
  systemctl mask bluetooth.service
  # blueman-mechanism is enabled (starts every boot, ~64MB peak, then idles
  # out after 30s) even though the applet is hidden and BT/radio are off.
  # Mask it too; toggle-bluetooth.sh unmasks it on BT enable.
  systemctl stop blueman-mechanism.service 2>/dev/null || true
  systemctl mask blueman-mechanism.service 2>/dev/null || true

  # tlp.service and tlp-pd.service are enabled/started by their packages;
  # tlp start applies the configuration that was just installed.
  tlp start || echo "WARN: tlp start failed; settings will apply on reboot."
  systemctl mask systemd-rfkill.service systemd-rfkill.socket

  # No systemd-rfkill to restore/persist radio state: the service above
  # re-asserts the off state after NetworkManager on every boot instead.
  systemctl enable --now t420-unused-devices-off.service || \
    echo "WARN: unused-device power-off service failed; check journalctl -u tlp -u t420-unused-devices-off"

  echo "==> [02] Installing radio toggle helpers for $TARGET_USER..."
  install -Dm755 "$SCRIPT_DIR/configs/home/.local/bin/toggle-bluetooth.sh" \
    "$TARGET_HOME/.local/bin/toggle-bluetooth.sh"
  install -Dm755 "$SCRIPT_DIR/configs/home/.local/bin/toggle-wwan.sh" \
    "$TARGET_HOME/.local/bin/toggle-wwan.sh"
  chown "$TARGET_USER:$TARGET_USER" \
    "$TARGET_HOME/.local/bin/toggle-bluetooth.sh" \
    "$TARGET_HOME/.local/bin/toggle-wwan.sh"

  # --- Webcam toggle (integrated setup_webcam_toggle.sh, laptop only) ---
  # uvcvideo is blacklisted at boot; the user loads/unloads it on demand
  # via a passwordless-sudo helper pinned to the exact modprobe path/args.
  echo "==> [02] Configuring webcam toggle (uvcvideo load on demand)..."
  install -Dm644 "$SCRIPT_DIR/configs/etc/modprobe.d/blacklist-webcam.conf" \
    /etc/modprobe.d/blacklist-webcam.conf
  MODPROBE_PATH=$(command -v modprobe || echo /usr/sbin/modprobe)
  printf '%s ALL=(ALL) NOPASSWD: %s uvcvideo, %s -r uvcvideo\n' \
    "$TARGET_USER" "$MODPROBE_PATH" "$MODPROBE_PATH" > /etc/sudoers.d/webcam-toggle
  chmod 0440 /etc/sudoers.d/webcam-toggle
  if command -v visudo >/dev/null 2>&1; then
    visudo -cf /etc/sudoers.d/webcam-toggle >/dev/null || \
      echo "WARN: generated webcam sudoers file failed visudo check" >&2
  fi
  install -d "$TARGET_HOME/.local/bin" "$TARGET_HOME/Desktop"
  sed "s|__MODPROBE_PATH__|$MODPROBE_PATH|g" \
    "$SCRIPT_DIR/configs/home/.local/bin/toggle-webcam.sh" \
    > "$TARGET_HOME/.local/bin/toggle-webcam.sh"
  chmod 0755 "$TARGET_HOME/.local/bin/toggle-webcam.sh"
  sed "s|__TARGET_HOME__|$TARGET_HOME|g" \
    "$SCRIPT_DIR/configs/home/Desktop/Toggle-Webcam.desktop" \
    > "$TARGET_HOME/Desktop/Toggle-Webcam.desktop"
  chmod 0755 "$TARGET_HOME/Desktop/Toggle-Webcam.desktop"
  chown "$TARGET_USER:$TARGET_USER" \
    "$TARGET_HOME/.local/bin/toggle-webcam.sh" \
    "$TARGET_HOME/Desktop/Toggle-Webcam.desktop"
  "$MODPROBE_PATH" -r uvcvideo 2>/dev/null || true
fi

# initramfs is regenerated once at the end of setup.sh, after the profile
# firmware and module blacklist changes are installed.
