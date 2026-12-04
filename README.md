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
