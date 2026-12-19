#!/usr/bin/env bash
set -euo pipefail

echo "==> [05] Deploying X11 keyboard config (US/RU/UA)..."
install -Dm644 "$SCRIPT_DIR/configs/etc/X11/xorg.conf.d/00-keyboard.conf" \
  /etc/X11/xorg.conf.d/00-keyboard.conf

# apt-listbugs/apt-listchanges are intentionally NOT installed any more
# (see base.list and the purge in module 06), so no apt config is deployed.

echo "==> [05] Deploying shell customizations into .bashrc..."
BASHRC="$TARGET_HOME/.bashrc"
if [[ ! -f "$BASHRC" ]]; then
  install -m 0644 /etc/skel/.bashrc "$BASHRC"
fi

# Replace the managed block on every run so updated customizations land
# without duplicating it. Everything lives in .bashrc itself; the legacy
# ~/.bashrc.d/90-local.sh layout (a sourcing loop) is removed.
sed -i '/^# >>> debian-xfce-setup >>>$/,/^# <<< debian-xfce-setup <<<$/d' "$BASHRC"
rm -f "$TARGET_HOME/.bashrc.d/90-local.sh"
rmdir --ignore-fail-on-non-empty "$TARGET_HOME/.bashrc.d" 2>/dev/null || true
{
  printf '\n# >>> debian-xfce-setup >>>\n'
  cat "$SCRIPT_DIR/configs/home/debian-xfce-setup.bashrc"
  printf '# <<< debian-xfce-setup <<<\n'
} >> "$BASHRC"
chown "$TARGET_USER:$TARGET_USER" "$BASHRC"

echo "==> [05] Deploying journal size cap (500M; takes effect on next boot)..."
# Not restarted here: this module may run in an installer/chroot
# environment where the target journald is not running.
install -Dm644 "$SCRIPT_DIR/configs/etc/systemd/journald.conf.d/10-size-cap.conf" \
  /etc/systemd/journald.conf.d/10-size-cap.conf

echo "==> [05] Deploying sshd drop-in (PermitRootLogin no; server masked by default, see module 06)..."
install -Dm644 "$SCRIPT_DIR/configs/etc/ssh/sshd_config.d/10-debian-xfce-setup.conf" \
  /etc/ssh/sshd_config.d/10-debian-xfce-setup.conf

echo "==> [05] Deploying xsct helper, systemd user timers, and XFCE configs..."
install -Dm755 "$SCRIPT_DIR/configs/home/.local/bin/daynight-temp" \
  "$TARGET_HOME/.local/bin/daynight-temp"

XFCONF_DST="$TARGET_HOME/.config/xfce4/xfconf/xfce-perchannel-xml"
install -d "$XFCONF_DST"
# Live-T420 snapshots: power manager, panel (main top + launcher dock),
# keyboard layout (us,ua,ru), terminal and titlebar layout.
for f in xfwm4.xml xfce4-power-manager.xml xfce4-panel.xml keyboard-layout.xml \
         xfce4-terminal.xml xsettings.xml; do
  install -Dm644 "$SCRIPT_DIR/configs/home/.config/xfce4/xfconf/xfce-perchannel-xml/$f" \
    "$XFCONF_DST/$f"
done

echo "==> [05] Deploying Remmina RDP profiles (wgAM5/wgVM, colordepth=64, fixed 1600x900 guest resolution)..."
install -Dm644 "$SCRIPT_DIR/configs/home/.local/share/remmina/group_rdp_wgam5_10-0-0-1.remmina" \
  "$TARGET_HOME/.local/share/remmina/group_rdp_wgam5_10-0-0-1.remmina"
install -Dm644 "$SCRIPT_DIR/configs/home/.local/share/remmina/group_rdp_wgvm_10-88-0-1.remmina" \
  "$TARGET_HOME/.local/share/remmina/group_rdp_wgvm_10-88-0-1.remmina"

echo "==> [05] Deploying XFCE panel launchers (panel-2 dock: htop, terminal, files, Chrome, Remmina, OnlyOffice, settings, OpenCode)..."
PANEL_DST="$TARGET_HOME/.config/xfce4/panel"
install -d "$PANEL_DST"
shopt -s nullglob
for launcher_dir in "$SCRIPT_DIR/configs/home/.config/xfce4/panel"/launcher-*; do
  for entry in "$launcher_dir"/*; do
    install -Dm644 "$entry" "$PANEL_DST/$(basename "$launcher_dir")/$(basename "$entry")"
  done
done
shopt -u nullglob
# The desktop session PATH does not include ~/.opencode/bin (only shells
# get it via .bashrc), so the OpenCode launcher needs an absolute path.
OPENCODE_BIN="$TARGET_HOME/.opencode/bin/opencode"
if [[ ! -x $OPENCODE_BIN ]]; then
  OPENCODE_BIN=$(command -v opencode || echo opencode)
fi
if [[ -f "$PANEL_DST/launcher-37/opencode.desktop" ]]; then
  sed -i "s|__OPENCODE_BIN__|$OPENCODE_BIN|g" "$PANEL_DST/launcher-37/opencode.desktop"
fi

echo "==> [05] Deploying autostart entries (blueman + MATE polkit agent hidden, Remmina applet on)..."
# blueman-applet: not loaded at startup (toggle-bluetooth.sh starts it on
# demand).  polkit-mate agent: hiding it prevents the duplicate-agent
# error with xfce-polkit even on images where mate-polkit is present;
# module 06 also purges the package.  Remmina applet: as live.
AUTOSTART_DST="$TARGET_HOME/.config/autostart"
install -d "$AUTOSTART_DST"
for f in blueman.desktop polkit-mate-authentication-agent-1.desktop remmina-applet.desktop; do
  install -Dm644 "$SCRIPT_DIR/configs/home/.config/autostart/$f" "$AUTOSTART_DST/$f"
done

echo "==> [05] Deploying GTK menu colors (match panel-1 solid background #DEDDDA)..."
install -Dm644 "$SCRIPT_DIR/configs/home/.config/gtk-3.0/gtk.css" \
  "$TARGET_HOME/.config/gtk-3.0/gtk.css"
install -Dm644 "$SCRIPT_DIR/configs/home/.config/gtk-4.0/gtk.css" \
  "$TARGET_HOME/.config/gtk-4.0/gtk.css"

echo "==> [05] Deploying Test Hibernation desktop launcher..."
install -Dm755 "$SCRIPT_DIR/configs/home/.local/bin/test-hibernate.sh" \
  "$TARGET_HOME/.local/bin/test-hibernate.sh"
install -d "$TARGET_HOME/Desktop"
sed "s|__TARGET_HOME__|$TARGET_HOME|g" \
  "$SCRIPT_DIR/configs/home/Desktop/Test-Hibernation.desktop" \
  > "$TARGET_HOME/Desktop/Test-Hibernation.desktop"
chmod 0755 "$TARGET_HOME/Desktop/Test-Hibernation.desktop"

echo "==> [05] Deploying print/scan/ssh toggle scripts and Desktop launchers..."
# toggle-printing.sh switches the masked CUPS stack (module 06) on/off;
# toggle-scanning.sh switches the SANE xerox_mfp backend entry for the
# Samsung SCX-3200 on/off and launches simple-scan when enabling;
# toggle-ssh.sh switches the masked SSH server (module 06) on/off for
# occasional LAN transfers between DT and NB.
install -Dm755 "$SCRIPT_DIR/configs/home/.local/bin/toggle-printing.sh" \
  "$TARGET_HOME/.local/bin/toggle-printing.sh"
install -Dm755 "$SCRIPT_DIR/configs/home/.local/bin/toggle-scanning.sh" \
  "$TARGET_HOME/.local/bin/toggle-scanning.sh"
install -Dm755 "$SCRIPT_DIR/configs/home/.local/bin/toggle-ssh.sh" \
  "$TARGET_HOME/.local/bin/toggle-ssh.sh"
for f in Toggle-Printing Toggle-Scanning Toggle-SSH Simple-Scan; do
  sed "s|__TARGET_HOME__|$TARGET_HOME|g" \
    "$SCRIPT_DIR/configs/home/Desktop/$f.desktop" \
    > "$TARGET_HOME/Desktop/$f.desktop"
  chmod 0755 "$TARGET_HOME/Desktop/$f.desktop"
done

echo "==> [05] Deploying mpv configuration (quality-menu script + bindings)..."
install -Dm644 "$SCRIPT_DIR/configs/home/.config/mpv/input.conf" \
  "$TARGET_HOME/.config/mpv/input.conf"
install -Dm644 "$SCRIPT_DIR/configs/home/.config/mpv/scripts/quality-menu.lua" \
  "$TARGET_HOME/.config/mpv/scripts/quality-menu.lua"
install -Dm644 "$SCRIPT_DIR/configs/home/.config/mpv/script-opts/quality-menu.conf" \
  "$TARGET_HOME/.config/mpv/script-opts/quality-menu.conf"
if [[ "$PROFILE" == "laptop" ]]; then
  # Intel HD 3000: vaapi hardware decode (see mpv.conf).
  MPV_CONF_SRC="$SCRIPT_DIR/configs/home/.config/mpv/mpv.conf"
else
  # Desktop 7950GT has no hardware decode at all: software decode of the
  # capped 480p stream (see mpv-desktop.conf).
  MPV_CONF_SRC="$SCRIPT_DIR/configs/home/.config/mpv/mpv-desktop.conf"
fi
install -Dm644 "$MPV_CONF_SRC" "$TARGET_HOME/.config/mpv/mpv.conf"

# Auto-run xsct schedule every 30 mins + on login via systemd --user (live values)
USER_SYSTEMD="$TARGET_HOME/.config/systemd/user"
install -d "$USER_SYSTEMD"
cat <<'EOF' > "$USER_SYSTEMD/daynight-temp.service"
[Unit]
Description=Apply xsct color temperature by time of day
After=graphical-session.target

[Service]
Type=oneshot
ExecCondition=/bin/sh -c 'test -S /tmp/.X11-unix/X0'
ExecStart=%h/.local/bin/daynight-temp auto
EOF

cat <<'EOF' > "$USER_SYSTEMD/daynight-temp.timer"
[Unit]
Description=Periodic xsct color temperature check

[Timer]
OnStartupSec=10s
OnCalendar=*:0/30
AccuracySec=1min

[Install]
WantedBy=timers.target
EOF

# The target user normally has no running systemd --user manager during
# setup, so "systemctl --user enable" would fail.  Create the symlink that
# enable would create instead; it takes effect at the next login.
install -d "$USER_SYSTEMD/timers.target.wants"
ln -sfn ../daynight-temp.timer "$USER_SYSTEMD/timers.target.wants/daynight-temp.timer"

# Mask gvfs volume monitors for device types that are never connected
# here: only Android (MTP) is used, so mask afc (iPhone/iPad), gphoto2
# (cameras) and goa (GNOME online accounts).  This only stops their idle
# volume polling; the gvfs-backends package stays (MTP, sftp/smb/... on
# demand in Thunar), as does the gvfs-udisks2 monitor (USB disks).
# Masks are /dev/null symlinks, exactly what systemctl --user mask
# creates; delete the symlink to unmask.
for u in gvfs-afc-volume-monitor.service gvfs-gphoto2-volume-monitor.service \
         gvfs-goa-volume-monitor.service; do
  ln -sfn /dev/null "$USER_SYSTEMD/$u"
done

chown -R "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.local" "$TARGET_HOME/.config"
chown "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/Desktop/Test-Hibernation.desktop" \
  "$TARGET_HOME/Desktop/Toggle-Printing.desktop" \
  "$TARGET_HOME/Desktop/Toggle-Scanning.desktop" \
  "$TARGET_HOME/Desktop/Toggle-SSH.desktop" \
  "$TARGET_HOME/Desktop/Simple-Scan.desktop" 2>/dev/null || true
chown -h "$TARGET_USER:$TARGET_USER" "$USER_SYSTEMD/timers.target.wants/daynight-temp.timer" \
  "$USER_SYSTEMD"/gvfs-{afc,gphoto2,goa}-volume-monitor.service
