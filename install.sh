#!/usr/bin/env bash
set -euo pipefail

GITHUB_USER="${GITHUB_USER:-Zheka17}"
GITHUB_REPO="${GITHUB_REPO:-DE_Setup}"
GITHUB_BRANCH="${GITHUB_BRANCH:-main}"
REPO_URL="${DE_SETUP_REPO_URL:-https://github.com/${GITHUB_USER}/${GITHUB_REPO}.git}"

PROFILE=""
TARGET_USER="${SUDO_USER:-}"
WG_MODE="prompt"   # prompt | yes | no
WG_CLIENT=""

usage() {
  cat <<'EOF'
DE_Setup installer - Debian XFCE setup plus optional WireGuard tunnels

Usage:
  sudo bash install.sh --profile desktop|laptop [options]

Options:
  --profile NAME       desktop or laptop (required unless prompted)
  --user NAME          desktop user to configure (default: SUDO_USER)
  --wireguard          configure WireGuard without asking
  --no-wireguard       skip WireGuard
  --wg-client dt|nb    WireGuard client profile (default: desktop=dt, laptop=nb)
  --repo USER/REPO     GitHub repository (default: Zheka17/DE_Setup)
  --branch NAME        Git branch (default: main)
  -h, --help           show this help

Typical fresh-install use:
  curl -fsSL https://raw.githubusercontent.com/Zheka17/DE_Setup/main/install.sh \
    -o "$HOME/de-setup-install.sh"
  sudo bash "$HOME/de-setup-install.sh" --profile laptop

The script clones/updates ~/DE_Setup, runs debian-xfce-setup/setup.sh, then
offers to run wg-home bootstrap/setup as the desktop user.  WireGuard setup is
interactive because it may ask for the Hetzner server passwords.
EOF
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile)   PROFILE="${2:?--profile needs a value}"; shift 2 ;;
    --user)      TARGET_USER="${2:?--user needs a value}"; shift 2 ;;
    --wireguard) WG_MODE="yes"; shift ;;
    --no-wireguard) WG_MODE="no"; shift ;;
    --wg-client) WG_CLIENT="${2:?--wg-client needs a value}"; shift 2 ;;
    --repo)
      repo_arg="${2:?--repo needs a value}"
      if [[ "$repo_arg" == */* ]]; then
        GITHUB_USER="${repo_arg%%/*}"
        GITHUB_REPO="${repo_arg#*/}"
      else
        GITHUB_REPO="$repo_arg"
      fi
      REPO_URL="https://github.com/${GITHUB_USER}/${GITHUB_REPO}.git"
      shift 2
      ;;
    --branch)    GITHUB_BRANCH="${2:?--branch needs a value}"; shift 2 ;;
    -h|--help)   usage; exit 0 ;;
    *) die "unknown option: $1 (use --help)" ;;
  esac
done

[[ "$EUID" -eq 0 ]] || die "run this with sudo, not as the desktop user"

if [[ -z "$TARGET_USER" || "$TARGET_USER" == "root" ]]; then
  TARGET_USER="$(logname 2>/dev/null || true)"
fi
[[ -n "$TARGET_USER" && "$TARGET_USER" != "root" ]] || \
  die "cannot determine the desktop user; pass --user NAME"

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)" || true
[[ -n "$TARGET_HOME" && -d "$TARGET_HOME" ]] || \
  die "cannot determine the home directory of user '$TARGET_USER'"

if [[ -z "$PROFILE" ]]; then
  [[ -t 0 ]] || die "pass --profile desktop|laptop"
  read -r -p "Profile [desktop/laptop]: " PROFILE
fi
case "$PROFILE" in
  desktop|laptop) ;;
  *) die "--profile must be desktop or laptop" ;;
esac

if [[ -z "$WG_CLIENT" ]]; then
  case "$PROFILE" in
    desktop) WG_CLIENT="dt" ;;
    laptop)  WG_CLIENT="nb" ;;
  esac
fi
case "$WG_CLIENT" in
  dt|nb) ;;
  *) die "--wg-client must be dt or nb" ;;
esac

run_as_user() {
  sudo -u "$TARGET_USER" -H -- "$@"
}

# git is needed to fetch the monorepo; sudo is used to run wg-home as the
# desktop user.  Both are normally present after a netinst, but be explicit.
missing=()
for cmd in git curl sudo; do
  command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
if [[ ${#missing[@]} -gt 0 ]]; then
  echo "==> Installing bootstrap prerequisites: ${missing[*]}"
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates "${missing[@]}"
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ -e "$SCRIPT_DIR/.git" && \
      -f "$SCRIPT_DIR/install.sh" && \
      -f "$SCRIPT_DIR/debian-xfce-setup/setup.sh" && \
      -f "$SCRIPT_DIR/wg-home/wg-home" ]]; then
  DE_SETUP_DIR="$SCRIPT_DIR"
  echo "==> Using local DE_Setup checkout: $DE_SETUP_DIR"
else
  DE_SETUP_DIR="$TARGET_HOME/DE_Setup"
  if [[ -d "$DE_SETUP_DIR/.git" ]]; then
    echo "==> Updating DE_Setup in $DE_SETUP_DIR"
    run_as_user git -C "$DE_SETUP_DIR" fetch --prune origin
    run_as_user git -C "$DE_SETUP_DIR" checkout "$GITHUB_BRANCH"
    run_as_user git -C "$DE_SETUP_DIR" pull --ff-only
  elif [[ -e "$DE_SETUP_DIR" && -n "$(ls -A "$DE_SETUP_DIR" 2>/dev/null)" ]]; then
    die "$DE_SETUP_DIR exists but is not a git checkout; move it aside first"
  else
    echo "==> Cloning DE_Setup into $DE_SETUP_DIR"
    run_as_user git clone --branch "$GITHUB_BRANCH" "$REPO_URL" "$DE_SETUP_DIR"
  fi
fi

[[ -f "$DE_SETUP_DIR/debian-xfce-setup/setup.sh" ]] || \
  die "missing $DE_SETUP_DIR/debian-xfce-setup/setup.sh"
[[ -f "$DE_SETUP_DIR/wg-home/wg-home" ]] || \
  die "missing $DE_SETUP_DIR/wg-home/wg-home"

echo "==> Running Debian XFCE setup (profile=$PROFILE, user=$TARGET_USER)"
DE_SETUP_DEFER_REBOOT=1 SUDO_USER="$TARGET_USER" \
  bash "$DE_SETUP_DIR/debian-xfce-setup/setup.sh" --profile "$PROFILE"

if [[ "$WG_MODE" == "prompt" ]]; then
  if [[ -t 0 ]]; then
    read -r -p "Configure WireGuard now? It will SSH to the Hetzner servers. [Y/n] " reply
    case "$reply" in
      ""|y|Y|yes|YES) WG_MODE="yes" ;;
      *) WG_MODE="no" ;;
    esac
  else
    echo "==> Non-interactive run: skipping WireGuard (use --wireguard to force)."
    WG_MODE="no"
  fi
fi

if [[ "$WG_MODE" == "yes" ]]; then
  printf -v wg_dir '%q' "$DE_SETUP_DIR/wg-home"
  printf -v wg_client '%q' "$WG_CLIENT"
  echo "==> WireGuard: bootstrapping SSH access for client $WG_CLIENT"
  if run_as_user env HOME="$TARGET_HOME" bash -lc \
      "cd $wg_dir && ./wg-home bootstrap --client $wg_client"; then
    echo "==> WireGuard: applying tunnels for client $WG_CLIENT"
    if ! run_as_user env HOME="$TARGET_HOME" bash -lc \
        "cd $wg_dir && ./wg-home setup --client $wg_client"; then
      echo "WARN: WireGuard setup did not finish; rerun later:" >&2
      echo "  cd $DE_SETUP_DIR/wg-home && ./wg-home setup --client $WG_CLIENT" >&2
    fi
  else
    echo "WARN: WireGuard SSH bootstrap failed; rerun later:" >&2
    echo "  cd $DE_SETUP_DIR/wg-home && ./wg-home bootstrap --client $WG_CLIENT" >&2
    echo "  cd $DE_SETUP_DIR/wg-home && ./wg-home setup --client $WG_CLIENT" >&2
  fi
else
  echo "==> WireGuard skipped. To configure later:"
  echo "  cd $DE_SETUP_DIR/wg-home && ./wg-home bootstrap --client $WG_CLIENT"
  echo "  cd $DE_SETUP_DIR/wg-home && ./wg-home setup --client $WG_CLIENT"
fi

echo "==> DE_Setup finished. Reboot when ready."
