#!/usr/bin/env bash
# Installs wgdir/wgedit. Runs as root locally or on a server.
set -euo pipefail

cat > /usr/local/bin/wgdir <<'EOF'
#!/bin/sh
set -eu
if sudo -h 2>&1 | grep -q -- '--chdir'; then
  exec sudo -D /etc/wireguard -s
else
  exec sudo bash -c 'cd /etc/wireguard && exec bash'
fi
EOF

cat > /usr/local/bin/wgedit <<'EOF'
#!/bin/sh
set -eu
[ $# -eq 1 ] || { echo "usage: wgedit <file>" >&2; exit 2; }
case "$1" in
  */*) echo "wgedit: use a bare filename inside /etc/wireguard" >&2; exit 2 ;;
esac
exec sudoedit "/etc/wireguard/$1"
EOF

chmod 755 /usr/local/bin/wgdir /usr/local/bin/wgedit
printf 'HELPERS=ok\n'
