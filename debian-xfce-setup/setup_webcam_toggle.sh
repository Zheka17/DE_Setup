#!/bin/bash
# Standalone/manual version of the webcam toggle.  The main setup now
# integrates the same thing for the laptop profile in modules/02 (using
# configs/home/.local/bin/toggle-webcam.sh), so this file is only needed
# to apply it by hand to an already-installed machine without re-running
# the full setup.
set -e

CURRENT_USER=$(whoami)
USER_HOME=$HOME
MODPROBE_PATH=$(command -v modprobe || echo "/sbin/modprobe")

echo "==> 1. Blacklisting uvcvideo driver on boot..."
echo "blacklist uvcvideo" | sudo tee /etc/modprobe.d/blacklist-webcam.conf > /dev/null

echo "==> 2. Configuring passwordless sudo for webcam toggle..."
echo "$CURRENT_USER ALL=(ALL) NOPASSWD: $MODPROBE_PATH uvcvideo, $MODPROBE_PATH -r uvcvideo" | sudo tee /etc/sudoers.d/webcam-toggle > /dev/null
sudo chmod 0440 /etc/sudoers.d/webcam-toggle

echo "==> 3. Creating toggle script in ~/.local/bin..."
mkdir -p "$USER_HOME/.local/bin"
cat << EOF > "$USER_HOME/.local/bin/toggle-webcam.sh"
#!/bin/bash
if lsmod | grep -q "^uvcvideo"; then
    sudo $MODPROBE_PATH -r uvcvideo
    notify-send -i camera-web-symbolic "Webcam Disabled" "Camera driver unloaded."
else
    sudo $MODPROBE_PATH uvcvideo
    notify-send -i camera-web-symbolic "Webcam Enabled" "Camera is ready to use."
fi
EOF
chmod +x "$USER_HOME/.local/bin/toggle-webcam.sh"

echo "==> 4. Creating XFCE Desktop launcher..."
mkdir -p "$USER_HOME/Desktop"
cat << EOF > "$USER_HOME/Desktop/Toggle-Webcam.desktop"
[Desktop Entry]
Version=1.0
Type=Application
Name=Toggle Webcam
Comment=Enable or disable the built-in camera
Exec=$USER_HOME/.local/bin/toggle-webcam.sh
Icon=camera-web
Terminal=false
Categories=System;Utility;
EOF
chmod +x "$USER_HOME/Desktop/Toggle-Webcam.desktop"

echo "==> 5. Unloading webcam driver for the current session..."
sudo "$MODPROBE_PATH" -r uvcvideo 2>/dev/null || true

echo "Done! Your webcam is now disabled by default. Double-click 'Toggle Webcam' on your desktop to switch it on or off."
