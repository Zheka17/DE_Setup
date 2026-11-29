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

Useful options:

```bash
--wireguard              # do not ask; run the WireGuard stage
--no-wireguard           # skip it
--wg-client dt|nb        # override the profile mapping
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
