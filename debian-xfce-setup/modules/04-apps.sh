#!/usr/bin/env bash
set -euo pipefail

echo "==> [04] Installing native Debian apps..."
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  $(read_pkg_list "$SCRIPT_DIR/packages/apps.list")

install -d -m 0755 /etc/apt/keyrings

# Fetch a signing key over HTTPS and dearmor it atomically, so a failed
# download never leaves an empty/partial keyring behind.
fetch_key() {
  local url=$1
  local dest=$2
  local tmp
  tmp=$(mktemp "${dest}.XXXXXX")
  if wget -qO- "$url" | gpg --dearmor --yes -o "$tmp" && [[ -s "$tmp" ]]; then
    chmod 0644 "$tmp"
    mv -f "$tmp" "$dest"
  else
    rm -f "$tmp"
    return 1
  fi
}

# 1. Official Firefox (non-ESR) via Mozilla APT repo (deb822)
echo "==> [04] Adding Mozilla APT repo for latest Firefox..."
fetch_key https://packages.mozilla.org/apt/repo-signing-key.gpg \
  /etc/apt/keyrings/packages.mozilla.org.gpg
cat <<'EOF' > /etc/apt/sources.list.d/mozilla.sources
Types: deb
URIs: https://packages.mozilla.org/apt
Suites: mozilla
Components: main
Signed-By: /etc/apt/keyrings/packages.mozilla.org.gpg
EOF
cat <<'EOF' > /etc/apt/preferences.d/mozilla
Package: firefox*
Pin: origin packages.mozilla.org
Pin-Priority: 1001
EOF

# 2. Google Chrome via official APT repo (deb822)
echo "==> [04] Adding Google Chrome APT repo..."
fetch_key https://dl.google.com/linux/linux_signing_key.pub \
  /etc/apt/keyrings/google-chrome.gpg
cat <<'EOF' > /etc/apt/sources.list.d/google-chrome.sources
Types: deb
URIs: https://dl.google.com/linux/chrome/deb/
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/google-chrome.gpg
EOF

# 3. OnlyOffice Desktop Editors via official APT repo (optional)
echo "==> [04] Adding OnlyOffice APT repo..."
if fetch_key https://download.onlyoffice.com/GPG-KEY-ONLYOFFICE \
  /etc/apt/keyrings/onlyoffice.gpg; then
  cat <<'EOF' > /etc/apt/sources.list.d/onlyoffice.sources
Types: deb
URIs: https://download.onlyoffice.com/repo/debian
Suites: squeeze
Components: main
Signed-By: /etc/apt/keyrings/onlyoffice.gpg
EOF
else
  echo "WARN: Could not fetch the OnlyOffice signing key; skipping its repo."
fi

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y firefox google-chrome-stable
DEBIAN_FRONTEND=noninteractive apt-get install -y onlyoffice-desktopeditors \
  || echo "WARN: OnlyOffice install failed; install its .deb manually."

# 4. OpenCode CLI (installed as TARGET_USER)
echo "==> [04] Installing OpenCode v2 CLI for $TARGET_USER..."
su - "$TARGET_USER" -s /bin/bash -c \
  'set -o pipefail; curl -fsSL https://opencode.ai/v2/install | bash'
