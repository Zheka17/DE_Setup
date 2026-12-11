# DE_Setup

Monorepo for a Debian testing + XFCE workstation setup and the home WireGuard
tooling used from those workstations.

## Layout

```
DE_Setup/
├── install.sh                 # fresh-install bootstrap
├── debian-xfce-setup/         # APT, XFCE, TLP, apps, configs
└── wg-home/                   # WireGuard client/server setup scripts
```

## APT sources

The installer rewrites the Debian archive entries to deb822 format and tracks
only Debian `testing`.  `testing-updates` and `testing-security` are omitted.

## System defaults

- The hardware clock is kept in UTC and chrony is enabled.  This prevents NTP
  from stepping the clock backwards, which makes WireGuard reject handshakes
  until the old timestamp expires.
- Speech Dispatcher, Orca, eSpeak, BRLTTY/XBrlAPI, and their background
  helpers are purged.  GTK's `at-spi2-core` stays because applications link
  against it.
- LibreOffice and Firefox ESR, which the Debian XFCE task installs, are
  purged when present; the setup installs OnlyOffice and Mozilla Firefox
  instead.
- `blueman` provides the graphical Bluetooth manager; `bluez` and
  `bluez-obexd` are pulled in as dependencies.  Intel Bluetooth firmware
  comes with `firmware-iwlwifi` (laptop profile); `bluez-firmware`
  (Broadcom/ST dongles/cards) is installed only by the desktop profile,
  and purged on the laptop if a base image brought it in.
- Firmware for hardware not present on either machine (the pre-split
  `firmware-linux-nonfree` zoo: `dahdi-firmware-nonfree` for Asterisk
  telephony cards, `firmware-qcom-dsp`, `-nvidia-graphics`, …) is purged
  by module 06 on both profiles; firmware actually needed is installed
  explicitly by the profile/base lists (`firmware-iwlwifi`,
  `intel-microcode`).
- Printing/scanning (Samsung SCX-3200): CUPS + SpliX (`printer-driver-splix`)
  for printing, SANE (`sane-utils`, `simple-scan`) for scanning.  No
  printing is expected for months, so the whole CUPS stack (socket
  included) is masked while the packages stay installed.  Desktop
  launchers `Toggle Printing` / `Toggle Scanning`
  (`~/.local/bin/toggle-printing.sh` / `toggle-scanning.sh`, deployed by
  module 05) switch printing (CUPS mask; enabling also detects the
  SCX-3200 over USB, registers the SpliX queue as default, and prints
  a test page on first creation) and scanning (SANE `xerox_mfp`
  backend entry) on and off; scanning does not involve CUPS and works
  while printing is masked.
- `setup.sh` ends with an `lspci -nnk` / `lsusb` hardware inventory so
  firmware/driver keepers can be verified against the actual devices.
- The installer marks nearly everything manual, so module 06 finishes
  with `apt-mark minimize-manual` before `autoremove`, letting orphaned
  dependencies of metapackages be cleaned up.  Task-recommended apps the
  setup supersedes (parole, quodlibet, synaptic, the
  `xserver-xorg-*-all` metapackages, the `wireguard` metapackage) are
  purged explicitly.
- zram is always enabled.  The disk swapfile is capped so at least 1 GiB stays
  free on `/`; hibernation is configured only when the swap area is at least
  as large as RAM.
- Shell aliases and the OpenCode/Hetzner convenience variables live in
  `~/.bashrc.d/90-local.sh`, sourced from `~/.bashrc`.

## Swap layout

zram is always enabled.  If `/etc/fstab` already contains a swap entry, the
installer keeps it and configures hibernation from it.  Otherwise it creates
`/swapfile` on `/`, capped so at least 1 GiB stays free.

On a small root partition, put the swapfile on a large data filesystem first:

```bash
sudo fallocate -l 6G /mnt/swapfile
sudo chmod 600 /mnt/swapfile
sudo mkswap /mnt/swapfile
sudo swapon /mnt/swapfile
echo '/mnt/swapfile none swap sw,pri=-2 0 0' | sudo tee -a /etc/fstab
```

Then run the installer; module 01 detects the entry and writes the
`resume=UUID=... resume_offset=...` configuration.  A swap partition works the
same way: add its UUID or label to `/etc/fstab` before running the installer:

```bash
LABEL=SWAP none swap sw,pri=-2 0 0
```

## Fresh install

Download the bootstrap and run it as root from a terminal.  Do **not** pipe it
directly into `sudo bash`: the WireGuard stage needs an interactive terminal
for SSH passwords and confirmations.

```bash
curl -fsSL https://raw.githubusercontent.com/Zheka17/DE_Setup/main/install.sh \
  -o "$HOME/de-setup-install.sh"
sudo bash "$HOME/de-setup-install.sh" --profile laptop
```

Use `--profile desktop` for the desktop machine.  The bootstrap:

1. Installs `git`/`sudo` if needed.
2. Clones or updates `~/DE_Setup`.
3. Runs `debian-xfce-setup/setup.sh` with the selected profile.
4. Offers to run `wg-home bootstrap` and `wg-home setup` for the matching
   WireGuard client (`desktop` → `dt`, `laptop` → `nb`).

Other options:

```bash
--repo USER/REPO         # override the GitHub repository
--branch NAME            # override the branch
```

## Run from an existing checkout

```bash
cd ~/DE_Setup
sudo bash install.sh --profile laptop
```

When `install.sh` is inside a checkout it uses that checkout instead of
cloning again.

## Update an existing install / move the disk

`install.sh` is intended to be re-run on an existing Debian testing system.
It updates the checkout, applies the current package lists and configs, and
does not touch user data outside the managed dotfiles.  This is the
recommended path when moving an existing SSD to new hardware: boot the new
machine, run the installer with the matching profile, and reboot.

```bash
cd ~/DE_Setup
git pull --ff-only
sudo bash install.sh --profile laptop
```

Review the module output for profile-specific packages (for example Intel
firmware and the T420 TLP settings) and adjust the profile lists if the new
machine uses different hardware.

## Install from a copied disk / offline checkout

If the repository was copied to another partition or disk, run the bootstrap
from that copy.  Keep the `.git` directory in the copy so `install.sh`
recognizes it as a checkout instead of trying to clone from GitHub.

For example, when the copy lives on an ext4 partition mounted at `/mnt`:

```bash
cd /mnt/DE_Setup
sudo bash install.sh --profile laptop
```

Make sure the partition is mounted first (`findmnt /mnt`); the path must match
where it is mounted on the target system.

The checkout does not need to live on the DATA partition.  If you are
relabeling or unmounting `/mnt`, keep a copy on `/home` (or a USB stick) and
run `install.sh` from there; module 01 mounts `LABEL=DATA` at `$HOME/DATA`
afterward.

The same options work, for example:

```bash
sudo bash install.sh --profile desktop --no-wireguard
sudo bash install.sh --profile laptop --wireguard --wg-client nb
```

## WireGuard launch options

The WireGuard stage runs after the base setup and is interactive because it may
ask for the Hetzner server passwords.

```bash
--wireguard              # run it without asking
--no-wireguard           # skip it
--wg-client dt|nb        # override the profile mapping
```

Profile mapping:

| Profile | WireGuard client |
|---|---|
| `desktop` | `dt` |
| `laptop` | `nb` |

## WireGuard

`wg-home` is interactive by design.  It can create/install an SSH key, copy it
to the Hetzner servers (asking for their passwords), generate WireGuard keys,
write the peer/config files, and start `wg-quick@wg0`.

To run it separately:

```bash
cd ~/DE_Setup/wg-home
./wg-home bootstrap --client dt
./wg-home setup --client dt
```

No private keys or passwords are committed.  Runtime logs are ignored by
`wg-home/.gitignore`.

The local client installs `wireguard-tools` only.  It deliberately does not
install `resolvconf`/`openresolv`: NetworkManager stays in charge of
`/etc/resolv.conf`, so DHCP DNS keeps working when the tunnel comes up.  The
generated configs do not use `DNS =`; if you add one later, install and
configure `resolvconf` explicitly.
