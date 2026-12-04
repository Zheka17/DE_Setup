#!/usr/bin/env bash
set -euo pipefail

echo "==> [03] Installing minimal X11 + XFCE..."
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  $(read_pkg_list "$SCRIPT_DIR/packages/xfce-minimal.list")

echo "==> [03] Installing full PipeWire stack..."
DEBIAN_FRONTEND=noninteractive apt-get install -y \
  $(read_pkg_list "$SCRIPT_DIR/packages/pipewire-full.list")
