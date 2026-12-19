#!/usr/bin/env bash
# Remmina RDP profiles (client) + xrdp window-fit watcher (AM5/VM).
#
# Client profiles wgAM5/wgVM (create them once in the Remmina GUI so the
# password lands in the keyring; this script only patches their settings):
#   colordepth=32     True Colour classic bitmaps. colordepth=63 (GFX RFX
#                     Progressive) produced green fringing/residue around
#                     icons, text and windows against xrdp; 32 is exact.
#   network=lan       no WAN throttling hint over the WireGuard tunnel
#   scale=1           scaled (local scaling only, guest resolution fixed)
#   viewmode=3        scrolled fullscreen (sane fallback if oversized)
#   resolution_mode=0 use custom resolution 1600x900 (resolution_width/height)
#   quality=9, window 1600x900 initial size
# Global remmina.pref: start_dynres=false, toolbar_pin_down=false.
# Fixed guest resolution on purpose: with dynres (scale=2) an accidental
# local window resize resizes the guest RandR display, xfdesktop then
# clamps/saves all desktop icons into the smaller grid (scrambled
# top-left), and the resized window size persists to the next login.
# Custom resolution makes the guest size profile-driven, immune to
# local resizes; trade-off is no DT<->NB auto size adaptation.
#
# Servers: installs remote/fit-windows.py + remote/xrdp-fit.service as a
# systemd user service on AM5/VM. The watcher polls _NET_WORKAREA every 2s
# and clamps any normal window extending outside it back inside, so when
# the same headless Xfce session is reused from a different-sized client
# (desktop 1920x1200 <-> laptop 1600x900) restored windows (e.g. Chrome's
# saved 1664x937 bounds) fit the new screen instead of spilling off it.
# On AM5 it also strips saved Resolution= entries from Xfce's displays.xml
# (backed up first) so xfsettingsd stops reimposing 1920x1200; the RDP
# client remains the only driver of display size.
#
# Existing profiles/pref are backed up to
# ~/.local/share/remmina-backup-remmina-rdp-<timestamp>/ first. If Remmina
# is running it is quit first (it would otherwise overwrite edits on exit);
# server X sessions are unaffected by the client-side quit.
#
# Usage: bin/remmina-rdp-setup.sh [--only am5|vm] [--client-only|--server-only] [--dry-run]
# Normally run via the wg-home entry point: ./wg-home remmina-rdp [--only ...]

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../servers.env
source "$REPO_DIR/servers.env"

DRY_RUN=0
ONLY="${ONLY:-}"
CLIENT_ONLY=0
SERVER_ONLY=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --only)        ONLY="${2:?--only needs a value}"; shift 2 ;;
    --client-only) CLIENT_ONLY=1; shift ;;
    --server-only) SERVER_ONLY=1; shift ;;
    --dry-run)     DRY_RUN=1; shift ;;
    -h|--help)     sed -n '2,36p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
case "$ONLY" in
  ""|am5|vm) ;;
  *) echo "--only must be am5 or vm" >&2; exit 2 ;;
esac
selected_servers() {
  if [[ -n "$ONLY" ]]; then printf '%s' "$ONLY"; else printf 'am5 vm'; fi
}

DATADIR="${XDG_DATA_HOME:-$HOME/.local/share}/remmina"
PREF="$HOME/.config/remmina/remmina.pref"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="${XDG_DATA_HOME:-$HOME/.local/share}/remmina-backup-remmina-rdp-$STAMP"

run() {
  if [[ "$DRY_RUN" == "1" ]]; then echo "DRY-RUN: $*"; else "$@"; fi
}

# ---------------------------------------------------------------- client ---
patch_client() {
  local profiles=()
  local s name
  for s in $(selected_servers); do
    case "$s" in
      am5) name=wgAM5 ;;
      vm)  name=wgVM ;;
    esac
    local found
    found="$(grep -l "^name=${name}\$" "$DATADIR"/*.remmina 2>/dev/null | head -n 1 || true)"
    if [[ -n "$found" ]]; then
      profiles+=("$found")
    else
      echo "remmina-rdp: no profile named $name in $DATADIR (create it in the Remmina GUI first); skipping"
    fi
  done

  if [[ "$DRY_RUN" == "1" ]]; then
    echo "DRY-RUN: quit remmina if running; back up ${profiles[*]:-none} $PREF to $BACKUP"
    echo "DRY-RUN: patch profiles: colordepth=32 network=lan scale=1 viewmode=3 window_width=1600 window_height=900 resolution_mode=0 resolution_width=1600 resolution_height=900 (quality=9 kept)"
    echo "DRY-RUN: patch $PREF: start_dynres=false toolbar_pin_down=false"
    return 0
  fi

  if pgrep -x remmina >/dev/null 2>&1; then
    echo "remmina-rdp: quitting running Remmina so it cannot overwrite edits on exit"
    remmina -q || true
    local i
    for i in 1 2 3 4 5 6 7 8 9 10; do
      pgrep -x remmina >/dev/null 2>&1 || break
      sleep 0.5
    done
    pgrep -x remmina >/dev/null 2>&1 && {
      echo "remmina-rdp: Remmina still running; quit it manually and re-run" >&2
      exit 1
    }
  fi

  if [[ ${#profiles[@]} -gt 0 || -f "$PREF" ]]; then
    run mkdir -p "$BACKUP"
    local f
    for f in "${profiles[@]}"; do run cp -a "$f" "$BACKUP/"; done
    [[ -f "$PREF" ]] && run cp -a "$PREF" "$BACKUP/"
    echo "remmina-rdp: backup in $BACKUP"
  fi

  python3 - "$PREF" "${profiles[@]}" <<'PY'
import sys

pref, profiles = sys.argv[1], sys.argv[2:]
SETTINGS = {
    "colordepth": "32",
    "network": "lan",
    "scale": "1",
    "viewmode": "3",
    "window_width": "1600",
    "window_height": "900",
    "resolution_mode": "0",
    "resolution_width": "1600",
    "resolution_height": "900",
}


def patch(path, settings):
    lines = open(path, encoding="utf-8").read().split("\n")
    for key, val in settings.items():
        hits = [i for i, ln in enumerate(lines) if ln.startswith(key + "=")]
        if len(hits) == 1:
            lines[hits[0]] = f"{key}={val}"
        elif not hits:
            lines.append(f"{key}={val}")
            print(f"remmina-rdp: {path}: appended missing {key}={val}")
        else:
            sys.exit(f"remmina-rdp: ABORT {path}: key {key!r} found {len(hits)} times")
    open(path, "w", encoding="utf-8").write("\n".join(lines))
    print(f"remmina-rdp: patched {path}")


for p in profiles:
    patch(p, SETTINGS)
patch(pref, {"start_dynres": "false", "toolbar_pin_down": "false"})
PY
}

# ---------------------------------------------------------------- server ---
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=10)

deploy_server() {
  local s="$1" ip="$2" user="$3"
  echo "== $s ($user@$ip)"
  if [[ "$DRY_RUN" == "1" ]]; then
    echo "DRY-RUN: scp remote/fit-windows.py remote/xrdp-fit.service -> $user@$ip"
    echo "DRY-RUN: systemctl --user enable --now xrdp-fit (verify is-active)"
    [[ "$s" == "am5" ]] && echo "DRY-RUN: strip Resolution= entries from ~/.config/xfce4/xfconf/xfce-perchannel-xml/displays.xml (backup .bak-remmina-rdp-$STAMP), restart xfsettingsd if changed"
    return 0
  fi
  ssh "${SSH_OPTS[@]}" "$user@$ip" 'mkdir -p ~/.local/bin ~/.config/systemd/user'
  scp -q "${SSH_OPTS[@]}" "$REPO_DIR/remote/fit-windows.py" "$user@$ip:.local/bin/fit-windows.py"
  scp -q "${SSH_OPTS[@]}" "$REPO_DIR/remote/xrdp-fit.service" "$user@$ip:.config/systemd/user/xrdp-fit.service"
  ssh "${SSH_OPTS[@]}" "$user@$ip" 'chmod +x ~/.local/bin/fit-windows.py'
  if [[ "$s" == "am5" ]]; then
    local strip_out
    strip_out="$(ssh "${SSH_OPTS[@]}" "$user@$ip" "python3 - '$STAMP'" <<'PY'
import os, sys
stamp = sys.argv[1]
p = os.path.expanduser("~/.config/xfce4/xfconf/xfce-perchannel-xml/displays.xml")
removed = 0
if os.path.exists(p):
    lines = open(p, encoding="utf-8").read().splitlines(True)
    kept = [ln for ln in lines if 'name="Resolution"' not in ln]
    removed = len(lines) - len(kept)
    if removed:
        open(p + ".bak-remmina-rdp-" + stamp, "w", encoding="utf-8").writelines(lines)
        open(p, "w", encoding="utf-8").writelines(kept)
print(f"displays.xml: removed {removed} Resolution entries")
PY
)"
    echo "$strip_out"
    if [[ "$strip_out" != *"removed 0 "* ]]; then
      ssh "${SSH_OPTS[@]}" "$user@$ip" \
        'pkill xfsettingsd 2>/dev/null; sleep 1; DISPLAY=:10 XAUTHORITY=~/.Xauthority setsid xfsettingsd </dev/null >/dev/null 2>&1 & echo xfsettingsd restarted' \
        || true
    fi
  fi
  ssh "${SSH_OPTS[@]}" "$user@$ip" \
    'systemctl --user daemon-reload && systemctl --user enable --now xrdp-fit && sleep 2 && systemctl --user is-active xrdp-fit'
}

[[ "$SERVER_ONLY" == "1" ]] || patch_client

if [[ "$CLIENT_ONLY" != "1" ]]; then
  for s in $(selected_servers); do
    case "$s" in
      am5) deploy_server am5 "$AM5_WG_IP" "$AM5_SSH_USER" ;;
      vm)  deploy_server vm "$VM_WG_IP" "$VM_SSH_USER" ;;
    esac
  done
fi

cat <<EOF

Done. Reopen Remmina (it was quit on the client) and connect wgAM5/wgVM.
Watcher log on each server: ~/.local/share/xrdp-fit/fit.log
Test resize immunity: drag the local window smaller/larger - the guest
stays 1600x900 and its desktop icons must not move. Oversized restored
windows (e.g. Chrome) are still clamped by the watcher.
EOF
