#!/usr/bin/env bash
set -euo pipefail

echo "==> [05] Deploying X11 keyboard config (US/RU/UA)..."
install -Dm644 "$SCRIPT_DIR/configs/etc/X11/xorg.conf.d/00-keyboard.conf" \
  /etc/X11/xorg.conf.d/00-keyboard.conf

echo "==> [05] Deploying apt-listbugs/apt-listchanges configuration..."
install -Dm644 "$SCRIPT_DIR/configs/etc/apt/apt.conf.d/99apt-listbugs-local" \
  /etc/apt/apt.conf.d/99apt-listbugs-local
install -Dm644 "$SCRIPT_DIR/configs/etc/apt/listchanges.conf.d/99-local.conf" \
  /etc/apt/listchanges.conf.d/99-local.conf

echo "==> [05] Deploying shell customizations..."
install -Dm644 "$SCRIPT_DIR/configs/home/.bashrc.d/90-local.sh" \
  "$TARGET_HOME/.bashrc.d/90-local.sh"

BASHRC="$TARGET_HOME/.bashrc"
if [[ ! -f "$BASHRC" ]]; then
  install -m 0644 /etc/skel/.bashrc "$BASHRC"
fi

# Replace the managed block on every run so updated customizations land
# without duplicating it.
sed -i '/^# >>> debian-xfce-setup >>>$/,/^# <<< debian-xfce-setup <<<$/d' "$BASHRC"
cat >> "$BASHRC" <<'EOF'

# >>> debian-xfce-setup >>>
if [ -d "$HOME/.bashrc.d" ]; then
  for _de_setup_rc in "$HOME"/.bashrc.d/*.sh; do
    [ -r "$_de_setup_rc" ] && . "$_de_setup_rc"
  done
  unset _de_setup_rc
fi
# <<< debian-xfce-setup <<<
EOF
chown "$TARGET_USER:$TARGET_USER" "$BASHRC" "$TARGET_HOME/.bashrc.d/90-local.sh"

echo "==> [05] Deploying xsct helper, systemd user timers, and XFCE configs..."
install -Dm755 "$SCRIPT_DIR/configs/home/.local/bin/daynight-temp" \
  "$TARGET_HOME/.local/bin/daynight-temp"

XFCONF_DST="$TARGET_HOME/.config/xfce4/xfconf/xfce-perchannel-xml"
install -d "$XFCONF_DST"
for f in xfwm4.xml xfce4-power-manager.xml xfce4-panel.xml; do
  install -Dm644 "$SCRIPT_DIR/configs/home/.config/xfce4/xfconf/xfce-perchannel-xml/$f" \
    "$XFCONF_DST/$f"
done

# Auto-run xsct schedule every 15 mins + on login via systemd --user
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
OnStartupSec=15s
OnCalendar=*:0/15
AccuracySec=1min

[Install]
WantedBy=timers.target
EOF

# The target user normally has no running systemd --user manager during
# setup, so "systemctl --user enable" would fail.  Create the symlink that
# enable would create instead; it takes effect at the next login.
install -d "$USER_SYSTEMD/timers.target.wants"
ln -sfn ../daynight-temp.timer "$USER_SYSTEMD/timers.target.wants/daynight-temp.timer"

chown -R "$TARGET_USER:$TARGET_USER" "$TARGET_HOME/.local" "$TARGET_HOME/.config" "$TARGET_HOME/.bashrc.d"
chown -h "$TARGET_USER:$TARGET_USER" "$USER_SYSTEMD/timers.target.wants/daynight-temp.timer"
