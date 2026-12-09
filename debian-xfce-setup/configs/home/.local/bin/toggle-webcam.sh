#!/bin/bash
# __MODPROBE_PATH__ is replaced with the resolved modprobe path at install
# time (module 02 / apply-t420-live.sh) so the NOPASSWD sudoers entry in
# /etc/sudoers.d/webcam-toggle matches the command exactly.
if lsmod | grep -q "^uvcvideo"; then
    sudo __MODPROBE_PATH__ -r uvcvideo
    notify-send -i camera-web-symbolic "Webcam Disabled" "Camera driver unloaded."
else
    sudo __MODPROBE_PATH__ uvcvideo
    notify-send -i camera-web-symbolic "Webcam Enabled" "Camera is ready to use."
fi
