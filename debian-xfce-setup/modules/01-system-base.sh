#!/usr/bin/env bash
set -euo pipefail

if [[ "$EUID" -ne 0 ]]; then
  echo "Error: Run as root (sudo bash $0)" >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# APT sources: keep the mirror chosen by the installer, but rewrite it in
# deb822 format and follow Debian testing.  Handles all three layouts a
# Debian installer can leave behind:
#   - classic /etc/apt/sources.list
#   - deb822 /etc/apt/sources.list.d/*.sources with direct URIs
#   - deb822 with apt's mirror+file:/etc/apt/mirrors/*.list indirection
# ---------------------------------------------------------------------------
echo "==> [01] Converting installer APT sources to deb822 (testing)..."

APT_SOURCES_DIR=/etc/apt/sources.list.d
APT_MIRROR=""

mirror_from_list_file() {
  local list=$1
  [[ -r "$list" ]] || return 1
  awk '!/^[[:space:]]*(#|$)/ { print $1; exit }' "$list"
}

add_source_uri() {
  local uri=$1
  [[ -n "$uri" ]] || return 0
  if [[ "$uri" == cdrom:* ]]; then
    return 0
  fi
  if [[ "$uri" =~ ^mirror\+file:(//)?(.+)$ ]]; then
    uri=$(mirror_from_list_file "${BASH_REMATCH[2]}") || return 0
    [[ -n "$uri" ]] || return 0
  fi
  uri=${uri%/}
  if [[ "$uri" == *security.debian.org* || "$uri" == */debian-security ]]; then
    # Security suites are intentionally not configured; only plain testing is
    # tracked.
    return 0
  fi
  [[ -n "$APT_MIRROR" ]] || APT_MIRROR=$uri
}

deb_uris_from_list_file() {
  awk '
    $1 == "deb" || $1 == "deb-src" {
      skip = 0
      for (i = 2; i <= NF; i++) {
        if (skip) {
          if ($i ~ /\]$/) skip = 0
          continue
        }
        if ($i ~ /^\[/) {
          if ($i !~ /\]$/) skip = 1
          continue
        }
        print $i
        next
      }
    }
  ' "$1"
}

deb_uris_from_sources_file() {
  awk '
    /^[[:space:]]*URIs:/ {
      sub(/^[[:space:]]*URIs:[[:space:]]*/, "")
      n = split($0, uri, /[[:space:]]+/)
      for (i = 1; i <= n; i++)
        if (uri[i] != "")
          print uri[i]
    }
  ' "$1"
}

is_debian_sources_file() {
  local file=$1
  if [[ $(basename "$file") == debian*.sources ]]; then
    return 0
  fi
  grep -qE '^[[:space:]]*(Signed-By:.*debian-archive-keyring\.gpg|URIs:.*(mirror\+file:|deb\.debian\.org|security\.debian\.org))' "$file"
}

if [[ -f /etc/apt/sources.list ]]; then
  while IFS= read -r uri; do
    add_source_uri "$uri"
  done < <(deb_uris_from_list_file /etc/apt/sources.list)
fi

shopt -s nullglob
for srcfile in "$APT_SOURCES_DIR"/*.sources; do
  if is_debian_sources_file "$srcfile"; then
    while IFS= read -r uri; do
      add_source_uri "$uri"
    done < <(deb_uris_from_sources_file "$srcfile")
  fi
done
shopt -u nullglob

APT_MIRROR=${APT_MIRROR:-http://deb.debian.org/debian}
APT_MIRROR=${APT_MIRROR%/}

echo "    Mirror:   $APT_MIRROR"

# Keep a timestamped copy of the installer configuration, then remove only
# the Debian archive entries so third-party repositories are not clobbered.
BACKUP_DIR="/etc/apt/sources.backup.$(date +%Y%m%d-%H%M%S)"
install -d -m 700 "$BACKUP_DIR"
if [[ -f /etc/apt/sources.list ]]; then
  cp -a /etc/apt/sources.list "$BACKUP_DIR/"
fi
shopt -s nullglob
for srcfile in "$APT_SOURCES_DIR"/*; do
  if [[ -f "$srcfile" ]]; then
    cp -a "$srcfile" "$BACKUP_DIR/"
  fi
done
shopt -u nullglob

rm -f /etc/apt/sources.list
shopt -s nullglob
for srcfile in "$APT_SOURCES_DIR"/*.sources; do
  if is_debian_sources_file "$srcfile"; then
    rm -f "$srcfile"
  fi
done
for srcfile in "$APT_SOURCES_DIR"/*.list; do
  if grep -qE '^[[:space:]]*deb(-src)?[[:space:]]+[^[:space:]]*(debian\.org|debian-security)' "$srcfile"; then
    rm -f "$srcfile"
  fi
done
shopt -u nullglob

install -d -m 0755 "$APT_SOURCES_DIR"
cat > "$APT_SOURCES_DIR/debian.sources" <<EOF
# Managed by debian-xfce-setup.  The installer mirror is preserved and the
# suites follow Debian testing (forky) instead of a fixed codename.
# testing-updates and testing-security are intentionally omitted; only plain
# testing is tracked, because testing receives updates directly.
Types: deb
URIs: ${APT_MIRROR}
Suites: testing
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
chmod 0644 "$APT_SOURCES_DIR/debian.sources"
echo "    Backup:   $BACKUP_DIR"

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get full-upgrade -y
DEBIAN_FRONTEND=noninteractive apt-get install -y $(read_pkg_list "$SCRIPT_DIR/packages/base.list")

echo "==> [01] Synchronizing the clock and writing a UTC hardware clock..."
timedatectl set-timezone Europe/Kyiv
timedatectl set-local-rtc 0 2>/dev/null || true
timedatectl set-ntp true 2>/dev/null || true
systemctl enable --now chrony 2>/dev/null || true

# Wait briefly for chrony; do not rewrite the RTC from an unsynchronized
# clock, which would preserve the offset and cause a backwards jump later.
for _ in {1..20}; do
  [[ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" == "yes" ]] && break
  sleep 1
done
if [[ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" == "yes" ]]; then
  hwclock --systohc --utc 2>/dev/null || true
else
  echo "    Warning: clock is not NTP-synchronized; RTC not rewritten." >&2
fi

echo "==> [01] Generating locales (en_US, ru_RU, uk_UA)..."
sed -i -E 's/^# *(en_US\.UTF-8|ru_RU\.UTF-8|uk_UA\.UTF-8)/\1/' /etc/locale.gen
locale-gen
update-locale LANG=en_US.UTF-8

# --- Configuration Variables ---
SWAPFILE_PATH="/swapfile"
SWAPFILE_SIZE_GB=6        # Preferred size; capped to leave 1 GiB free on /
DISK_SWAP_PRIORITY=-2
TMPFS_SIZE="512M"

# Live T420 cmdline (verified 2026-12): quiet (installer) mitigations=off
# workqueue.power_efficient=1 zswap.enabled=0 resume=UUID=<swap>.  workqueue
# is easy to lose on a fresh install (the installer does not add it), so it
# is owned by this script like the others; resume= is added per-swap below.
GRUB_EXTRA_ARGS="mitigations=off workqueue.power_efficient=1 zswap.enabled=0"

echo "==> [01] Configuring disk swap and detecting the hibernation target..."
RESUME_UUID=""
RESUME_OFFSET=""

# Check if a swap partition or file already exists in /etc/fstab
EXISTING_SWAP=$(awk '$1 !~ /^#/ && $3 == "swap" {print $1; exit}' /etc/fstab)

if [[ -n "${EXISTING_SWAP}" ]]; then
    echo "    Found existing swap in /etc/fstab: ${EXISTING_SWAP}"
    sed -i -E "/^[[:space:]]*[^#[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+swap[[:space:]]+/ { /(^|[[:space:],])pri=/! s/^([[:space:]]*[^#[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+swap[[:space:]]+[^[:space:]]+)/\1,pri=${DISK_SWAP_PRIORITY}/ }" /etc/fstab
    swapon -a 2>/dev/null || true

    case "${EXISTING_SWAP}" in
        UUID=*)
            RESUME_UUID="${EXISTING_SWAP#UUID=}"
            ;;
        LABEL=*)
            # blkid -L prints the device node; use -t LABEL=... to query the
            # tag and request the UUID value explicitly.
            RESUME_UUID=$(blkid -t "LABEL=${EXISTING_SWAP#LABEL=}" -s UUID -o value) || true
            ;;
        PARTUUID=*)
            RESUME_UUID=$(blkid -t PARTUUID="${EXISTING_SWAP#PARTUUID=}" -s UUID -o value) || true
            ;;
        *)
            if [[ -b "${EXISTING_SWAP}" ]]; then
                RESUME_UUID=$(blkid -s UUID -o value "${EXISTING_SWAP}") || true
            elif [[ -f "${EXISTING_SWAP}" ]]; then
                RESUME_UUID=$(findmnt -no UUID -T "${EXISTING_SWAP}") || true
                RESUME_OFFSET=$(filefrag -v "${EXISTING_SWAP}" | awk '$1=="0:" {print substr($4, 1, length($4)-2)}') || true
            fi
            ;;
    esac

    # Guard against values such as "UUID=/dev/sda4": a malformed resume
    # target makes initramfs-tools warn and can break hibernation.
    if [[ -n "${RESUME_UUID}" && ! "${RESUME_UUID}" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
        echo "    Warning: ignoring invalid resume UUID '${RESUME_UUID}'." >&2
        RESUME_UUID=""
    fi
else
    # Never fill the root filesystem: keep at least 1 GiB free.  The old
    # fixed 6 GiB allocation aborted setup on small (14 GiB) root partitions.
    AVAIL_GB=$(( $(df -B1 --output=avail / | tail -1) / 1024 / 1024 / 1024 ))
    CREATE_GB=${SWAPFILE_SIZE_GB}
    if (( AVAIL_GB - 1 < CREATE_GB )); then
        CREATE_GB=$(( AVAIL_GB - 1 ))
    fi

    if (( CREATE_GB < 1 )); then
        echo "    Warning: only ${AVAIL_GB}G free on /; skipping disk swap." >&2
    else
        echo "    No disk swap found. Creating ${CREATE_GB}G ${SWAPFILE_PATH}..."
        if [[ -f "${SWAPFILE_PATH}" ]]; then
            # A previous interrupted run may have left a partial file; it is
            # not a valid swap area, so recreate it.
            swapoff "${SWAPFILE_PATH}" 2>/dev/null || true
            rm -f "${SWAPFILE_PATH}"
        fi
        if ! fallocate -l "${CREATE_GB}G" "${SWAPFILE_PATH}" 2>/dev/null; then
            dd if=/dev/zero of="${SWAPFILE_PATH}" bs=1G count="${CREATE_GB}" status=progress
        fi
        chmod 0600 "${SWAPFILE_PATH}"
        mkswap "${SWAPFILE_PATH}"
        swapon "${SWAPFILE_PATH}"
        echo "${SWAPFILE_PATH}  none  swap  sw,pri=${DISK_SWAP_PRIORITY}  0  0" >> /etc/fstab

        # Hibernation needs swap at least as large as RAM.  Round RAM up.
        RAM_GB=$(( ($(awk '/^MemTotal:/ {print $2}' /proc/meminfo) + 1048575) / 1048576 ))
        if (( CREATE_GB >= RAM_GB )); then
            RESUME_UUID=$(findmnt -no UUID -T "${SWAPFILE_PATH}") || true
            RESUME_OFFSET=$(filefrag -v "${SWAPFILE_PATH}" | awk '$1=="0:" {print substr($4, 1, length($4)-2)}') || true
        else
            echo "    Warning: ${CREATE_GB}G swap < ${RAM_GB}G RAM; hibernation stays disabled." >&2
        fi
    fi
fi

echo "==> [01] Wiring up hibernation (initramfs + GRUB)..."

set_grub_cmdline() {
    local add="$1" cmdline new
    # Strip parameters this script owns, then append the current values.
    # This keeps re-runs from accumulating duplicate/stale arguments.
    cmdline=$(sed -n 's/^GRUB_CMDLINE_LINUX_DEFAULT="\([^"]*\)".*/\1/p' /etc/default/grub)
    cmdline=$(printf '%s\n' "${cmdline}" | sed -E 's/[[:space:]]*(mitigations=[^[:space:]]*|workqueue\.power_efficient=[^[:space:]]*|zswap\.enabled=[^[:space:]]*|resume=[^[:space:]]*|resume_offset=[0-9]+)//g; s/^[[:space:]]+//; s/[[:space:]]+$//; s/[[:space:]]+/ /g')
    new="${cmdline:+${cmdline} }${add}"

    if grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub; then
        sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"${new}\"|" /etc/default/grub
    else
        printf 'GRUB_CMDLINE_LINUX_DEFAULT="%s"\n' "${new}" >> /etc/default/grub
    fi
}

if [[ -f /etc/default/grub ]]; then
    if [[ -n "${RESUME_UUID}" ]]; then
        install -d /etc/initramfs-tools/conf.d
        echo "RESUME=UUID=${RESUME_UUID}" > /etc/initramfs-tools/conf.d/resume
        GRUB_ADD="${GRUB_EXTRA_ARGS} resume=UUID=${RESUME_UUID}"
        if [[ -n "${RESUME_OFFSET}" ]]; then
            GRUB_ADD="${GRUB_ADD} resume_offset=${RESUME_OFFSET}"
        fi
        set_grub_cmdline "${GRUB_ADD}"
    else
        echo "    No usable hibernation swap; clearing stale resume settings."
        rm -f /etc/initramfs-tools/conf.d/resume
        set_grub_cmdline "${GRUB_EXTRA_ARGS}"
    fi
    # initramfs generation is deferred to the end of setup.sh so it runs once,
    # after all firmware, blacklist, and resume changes are in place.
    update-grub
else
    echo "    Warning: /etc/default/grub not found; skipping kernel cmdline update." >&2
fi

echo "==> [01] Capping /tmp tmpfs (${TMPFS_SIZE}, noatime)..."

sed -i '\|[[:space:]]/tmp[[:space:]]|d' /etc/fstab
echo "tmpfs  /tmp  tmpfs  rw,nosuid,nodev,noatime,mode=1777,size=${TMPFS_SIZE}  0  0" >> /etc/fstab

if [[ "$(findmnt -no FSTYPE --target /tmp)" == "tmpfs" ]]; then
    mount -o "remount,size=${TMPFS_SIZE},noatime,nosuid,nodev" /tmp
else
    echo "    /tmp is currently on $(findmnt -no FSTYPE --target /tmp); the tmpfs mount takes effect after reboot."
fi

echo "==> [01] Installing zram, sysctl, and service configuration..."
install -Dm644 "$SCRIPT_DIR/configs/etc/systemd/zram-generator.conf" /etc/systemd/zram-generator.conf
install -Dm644 "$SCRIPT_DIR/configs/etc/sysctl.d/99-workstation.conf" /etc/sysctl.d/99-workstation.conf
sysctl --system >/dev/null

# earlyoom tuned for small RAM + large swap (see configs/etc/default/earlyoom):
# stock thresholds almost never fire when swap is ~10GB and mostly free.
install -Dm644 "$SCRIPT_DIR/configs/etc/default/earlyoom" /etc/default/earlyoom
systemctl restart earlyoom 2>/dev/null || true

# fstrim.timer (util-linux) and earlyoom are already enabled by their packages.
systemctl daemon-reload
systemctl start systemd-zram-setup@zram0.service || true
if ! swapon --show=NAME --noheadings 2>/dev/null | grep -qx '/dev/zram0'; then
    echo "    Warning: /dev/zram0 is not active; check zram-generator." >&2
fi

echo "==> [01] Optimizing fstab mount options & auto-mounting LABEL=DATA..."
# Switch relatime/defaults on root to include noatime safely (keeps ext4 default data=ordered)
cp /etc/fstab "/etc/fstab.bak.$(date +%s)"
sed -i -E '/^[^#][^[:space:]]*[[:space:]]+\/[[:space:]]+ext4[[:space:]]+/ { /(^|[[:space:],])noatime([,[:space:]]|$)/! s/^([^[:space:]]+[[:space:]]+\/[[:space:]]+ext4[[:space:]]+[^[:space:]]+)/\1,noatime/ }' /etc/fstab

if blkid -t LABEL=DATA >/dev/null 2>&1; then
  DATA_UUID=$(blkid -t LABEL=DATA -s UUID -o value) || true
  DATA_FSTYPE=$(blkid -t LABEL=DATA -o value -s TYPE) || DATA_FSTYPE=ext4
  MOUNT_OPTS="defaults,noatime,nofail,x-systemd.device-timeout=5s"
  MOUNT_POINT="$TARGET_HOME/DATA"
  install -d -o "$TARGET_USER" -g "$TARGET_USER" "$MOUNT_POINT"

  # Older versions used "blkid -L", which prints the device node rather than
  # the requested value and produced entries such as
  # "LABEL=DATA /home/user/DATA /dev/sda3 ...".  Repair the filesystem type
  # field in place so mount(8) does not treat /dev/sda3 as a filesystem type.
  if awk -v mp="$MOUNT_POINT" \
      '$1 !~ /^#/ && $2 == mp && $3 ~ /^\// { found = 1 } END { exit !found }' /etc/fstab; then
    echo "    Repairing malformed DATA fstab entry..."
    awk -v mp="$MOUNT_POINT" -v fs="${DATA_FSTYPE:-ext4}" '
      $1 !~ /^#/ && $2 == mp && $3 ~ /^\// { $3 = fs }
      { print }
    ' /etc/fstab > /etc/fstab.tmp && chmod 0644 /etc/fstab.tmp && mv /etc/fstab.tmp /etc/fstab
  fi

  DATA_CONFIGURED=0
  if awk -v mp="$MOUNT_POINT" -v uuid="UUID=${DATA_UUID}" -v label="LABEL=DATA" \
      '($1 == label || $1 == uuid) && $2 == mp { found = 1 } END { exit !found }' /etc/fstab; then
    DATA_CONFIGURED=1
  elif awk -v uuid="UUID=${DATA_UUID}" -v label="LABEL=DATA" \
      '$1 == label || $1 == uuid { found = 1 } END { exit !found }' /etc/fstab; then
    echo "    Warning: DATA is already configured for another mountpoint; leaving /etc/fstab alone." >&2
  else
    printf 'LABEL=DATA  %s  %s  %s  0  2\n' "$MOUNT_POINT" "${DATA_FSTYPE:-ext4}" "$MOUNT_OPTS" >> /etc/fstab
    DATA_CONFIGURED=1
  fi

  if (( DATA_CONFIGURED )); then
    if ! mountpoint -q "$MOUNT_POINT"; then
      if ! mount "$MOUNT_POINT"; then
        echo "    Warning: could not mount $MOUNT_POINT; check /etc/fstab." >&2
      fi
    fi
    chown "$TARGET_USER:$TARGET_USER" "$MOUNT_POINT" || true
  fi
else
  echo "    Note: No partition with LABEL=DATA found yet. Label it later with 'e2label /dev/sdXY DATA'."
fi

echo "    GRUB cmdline: $(grep '^GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub || true)"
echo "    Reboot once to activate hibernation; test with: sudo systemctl hibernate"
