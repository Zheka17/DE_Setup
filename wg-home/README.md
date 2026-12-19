# wg-home

Scripted WireGuard access from home clients (DT, NB) to two Hetzner servers
(AM5, VM). Client-driven: run it on DT or NB; it SSHes to the servers.

## Design

- Only client -> server tunnels. No server-to-server, no DT <-> NB, no NAT,
  no forwarding, no full tunnel, no DNS changes, no IPv6.
- One `wg0` per host. Clients have one peer per server; servers have one
  `[Peer]` block per client.
- AM5: `10.0.0.0/24`, AM5 `.1`, NB `.2`, DT `.3`.
- VM: `10.88.0.0/24`, VM `.1`, NB `.2`, DT `.3`.
- Client AllowedIPs are only the server `/32`s. No broad `10/8` route.
- The client has two `/32` addresses on one `wg0`. Linux would otherwise use
  the first address as the source for both peers, so the client config pins the
  source per server:
  `PostUp = ip route replace <server>/32 dev %i src <client-ip>`.
  Without this, VM would drop DT's packets because their source would be
  `10.0.0.3` instead of `10.88.0.3`.
- Servers listen on UDP 51820. Clients use no fixed port.
- MTU: DT 1420, NB 1280, servers 1280. Keepalive 25 on clients, 0 on servers.
- `wg0.conf` is generated from `/etc/wireguard/peers/*.conf`; do not hand-edit
  it. Edit peer files instead.
- No backups are kept. A setup run replaces `wg0.conf` and removes old
  top-level key files referenced by the replaced config. This is a clean
  rebuild, not a migration.

### WireGuard keys: the "hybrid" style

Only WireGuard keys are involved; SSH keys are separate.

- The **private** key is a root-only file:
  `/etc/wireguard/keys/<host>_private.key` (0600).
- `wg0.conf` loads it with
  `PostUp = wg set %i private-key /etc/wireguard/keys/<host>_private.key`.
- **Public** keys are ordinary inline `[Peer]` entries. There are no
  `PostUp = wg set peer ...` lines.

Why this shape: it keeps the private key out of `wg0.conf` and matches the
style already used on AM5, while keeping peers readable and editable. The
catch is that `wg-quick strip` omits `PostUp`, so do **not** use
`wg syncconf` with this layout; it would also drop the client source routes.
Live peer changes use `wg set`; the scripts restart `wg-quick@wg0` instead.

If you prefer everything inline, replace the `PostUp` line with
`PrivateKey = ...`; that is the only difference.

### MTU is per interface, not per connection

The server does not negotiate an MTU with a client. `MTU = 1280` in the
server's `[Interface]` is a property of the server's `wg0` and applies to every
peer. DT and NB each have their own interface MTU.

`1280` on the servers is the safe value for NB behind mobile tethering. DT can
use `1420` because it is wired. For TCP to the servers, the server's `1280`
still governs the MSS it advertises, so DT's `1420` mainly affects DT's own
send limit. If you ever see large-packet trouble on DT, set DT to `1280` too;
it is a one-line change in `clients/dt.env`.

## Why no `~/wireguard` symlink

`/etc/wireguard` is `0700 root:root`. A symlink does not bypass that; making it
work requires giving `zheka` read access to private keys. Instead use:

```bash
sudo -D /etc/wireguard -s          # root shell in the directory
sudoedit /etc/wireguard/wg0.conf   # safe edit
ssh -t am5 'sudo -D /etc/wireguard -s'
```

`./wg-home expose --client dt` installs `wgdir` and `wgedit` helpers locally
and on the selected servers:

```bash
wgdir                 # root shell in /etc/wireguard
wgedit wg0.conf       # sudoedit /etc/wireguard/wg0.conf
```

## Addresses

| Host | Public IPv4 | WG address | SSH |
|---|---|---|---|
| AM5 | 138.201.82.251 | 10.0.0.1/24 | zheka@138.201.82.251 |
| VM | 88.198.151.101 | 10.88.0.1/24 | zheka@88.198.151.101 |
| DT | dynamic | 10.0.0.3/32, 10.88.0.3/32 | local |
| NB | dynamic | 10.0.0.2/32, 10.88.0.2/32 | local |

## Prerequisites

- Debian testing/sid, user `zheka` with sudo on all four hosts.
- SSH password auth enabled initially; the bootstrap installs an SSH key.
- Hetzner firewall allows TCP 22 and UDP 51820 to AM5 and VM.
  UDP 51820 on VM must be opened in the Hetzner console; the script cannot
  change the Hetzner firewall.
- Run from the client, not from the servers.

## Bootstrap SSH

Run once on each client. It creates `~/.ssh/id_ed25519` if needed, copies the
public key to both servers (you will type the server passwords), and adds
`Host am5` / `Host vm` aliases to `~/.ssh/config`.

```bash
./wg-home bootstrap --client dt
```

The SSH key is created without a passphrase so the setup can run without an
agent. An existing `~/.ssh/id_ed25519` is left as-is; if it has a passphrase,
load it with `ssh-add` before running the scripts. A passphrase is only useful
if you want the private key encrypted at rest. Sudo is not cached by bootstrap;
each stage prompts when it needs root, both locally and over SSH.

## Remmina SSH profiles

RDP profiles (`wgAM5`, `wgVM`) use the WireGuard addresses. SSH profiles
must do the same: public TCP/22 to both servers times out from DT
(`ssh am5` / `ssh vm` hang, while `ping` works), although sshd listens on
`0.0.0.0:22` on both. `protocol=SSH` is built into Remmina 1.4.44
(libssh); there is no `remmina-plugin-ssh` package in Debian testing.

```bash
./wg-home remmina-ssh              # --only am5|vm, --dry-run to preview
# equivalently: bin/remmina-ssh-setup.sh
```

Writes `sshAM5` (`zheka@10.0.0.1`) and `sshVM` (`zheka@10.88.0.1`) with
`ssh_auth=1` (SSH identity file) and `ssh_privatekey=~/.ssh/id_ed25519`,
and adds `am5-wg` / `vm-wg` aliases to `~/.ssh/config`. Previous SSH
profiles are backed up to `~/.local/share/remmina-backup-remmina-ssh-*/`.
Use these SSH tabs when RDP is broken — that is how a server can be
repaired without console access.

## Remmina RDP profiles + xrdp window-fit

RDP profiles (`wgAM5`, `wgVM`) keep `quality=9`, but use settings
chosen for xrdp (not Windows RDP) and for one persisted headless
session at a fixed size:

- `colordepth=32` (True Colour). `63` (GFX RFX Progressive) produced
  green fringing/residue around icons, text and windows against xrdp;
  classic bitmaps are pixel-exact and cheapest on both ends.
- `network=lan` (no WAN throttling hint over WireGuard; identical local
  flags to `wan`, but xrdp would cap H.264 bitrate under `wan`),
  `viewmode=3` (scrolled fullscreen), 1600x900 initial window.
- **Fixed guest resolution, no dynres:** `resolution_mode=0` (custom
  1600x900) + `scale=1` (scaled), global `start_dynres=false`.
  Dynamic resolution (`scale=2`/`resolution_mode=1`) made an
  accidental local window resize resize the guest RandR display:
  xfdesktop clamped all desktop icons into the smaller grid and
  saved that layout, and the resized window persisted to the next
  login (wgVM at 640x480, icons scrambled top-left). With a custom
  resolution the guest size is profile-driven and immune to local
  resizes — trade-off: no DT 1920x1200 <-> NB 1600x900 auto-sizing.
  (Manually toggling "Dynamic resolution" in the toolbar would
  save `scale=2` back into the profile; don't.)
- Global `toolbar_pin_down=false`: a pinned floating toolbar never
  auto-hides (`show || pin_down`) and blocks apps underneath it;
  clicking the pin on the bar toggles+saves it instantly.

```bash
./wg-home remmina-rdp              # --only am5|vm, --dry-run to preview
# equivalently: bin/remmina-rdp-setup.sh [--client-only|--server-only]
```

Create the `wgAM5`/`wgVM` profiles once in the Remmina GUI (password in
the keyring); the script only patches their settings, backing up first
to `~/.local/share/remmina-backup-remmina-rdp-*/` and quitting a running
Remmina so it cannot overwrite edits on exit.

Serverside it installs `remote/fit-windows.py` + `remote/xrdp-fit.service`
as a systemd user service (`xrdp-fit`, restart-on-failure) on AM5/VM.
The watcher polls `_NET_WORKAREA` every 2 s and clamps any normal window
extending outside it back inside (maximized/panel/iconic windows are
left to the WM). Retained as a guard for apps with saved oversized
bounds (e.g. Chrome restoring to 1664x937) even though the profile's
fixed 1600x900 guest resolution no longer drives RandR size switches.
Log: `~/.local/share/xrdp-fit/fit.log`. On AM5 the script also strips
saved `Resolution=` entries (1920x1200) from Xfce's `displays.xml`
(backed up alongside as `.bak-remmina-rdp-*`) so `xfsettingsd` stops
reimposing the old size.
No `xrdp.ini` changes are needed (`allow_multimon`, bitmap cache/
compression, bulk compression and `max_bpp=32` are already set).

## Staged rollout

```bash
# on DT
./wg-home bootstrap --client dt
./wg-home expose --client dt
./wg-home setup --client dt --only am5
./wg-home remmina-ssh --only am5
# test: ping 10.0.0.1 and Remmina to 10.0.0.1 (RDP wgAM5, SSH sshAM5)

./wg-home setup --client dt --only vm
./wg-home remmina-ssh    # adds sshVM; sshAM5 is left unchanged
# test: ping 10.0.0.1 and 10.88.0.1, Remmina to both

# on NB
./wg-home bootstrap --client nb
./wg-home expose --client nb
./wg-home setup --client nb
./wg-home remmina-ssh
# test on Wi-Fi, then on mobile tethering
```

`--only am5` updates only that server's peer. Existing peers on the client are
preserved because the client config is rendered from all peer files. Adding VM
later does not remove the AM5 peer.

Keys are generated fresh when the new key layout has no key yet. Existing keys
in `/etc/wireguard/keys/` are kept so that adding a second client does not
break the first. Old top-level keys referenced by the replaced `wg0.conf` are
removed after a successful run; keys under `/etc/wireguard/keys/` are never
removed by the cleanup.

## What a setup run does

1. Installs `wireguard-tools` locally and on the selected servers if missing.
2. Checks that the SSH key from `bootstrap` works for the selected servers.
3. Generates the client private key if missing and sends its public key to the
   servers.
4. On each server: generates the server key if missing, writes
   `peers/<client>.conf`, renders `wg0.conf`, validates it with
   `wg-quick strip`, stops the old `wg0`, and starts the new one.
5. Writes the client's `peers/<server>.conf`, renders the client `wg0.conf`,
   validates it, and restarts `wg-quick@wg0`.
6. Pings the selected servers' WireGuard addresses.

## Layout

```
wg-home
servers.env
clients/dt.env
clients/nb.env
lib/common.sh
remote/client-key.sh
remote/client-apply.sh
remote/server-setup.sh
remote/install-helpers.sh
remote/fit-windows.py
remote/xrdp-fit.service
bin/wgdir
bin/wgedit
bin/remmina-ssh-setup.sh
bin/remmina-rdp-setup.sh
```

Runtime locations on each host:

```
/etc/wireguard/wg0.conf
/etc/wireguard/keys/<host>_private.key
/etc/wireguard/keys/<host>_public.key
/etc/wireguard/peers/<peer>.conf
```

## Safety

- `--dry-run` prints actions without changing anything.
- Interactive by default; `--yes` skips stage pauses.
- Never stores passwords or private keys in the repo.
- The scripts stop `wg-quick@wg0`, replace the config, and start it again.
  Existing tunnels drop briefly during a setup run.
- `wg-quick@wg0` is enabled at boot.
- No automatic recovery. If a run fails, inspect with `./wg-home status` and
  `sudo wg show wg0`, fix the reported problem, and rerun.

## Troubleshooting

```bash
./wg-home status --client dt
sudo wg show wg0
ip route show dev wg0
ssh -t am5 'sudo wg show wg0'
```

If a server's handshake counter stays at zero, check the Hetzner firewall for
UDP 51820 and confirm the client's `Endpoint` uses the server's public IPv4.

### xrdp: "error loading libxup.so specified in xrdp.ini"

Symptom (AM5, 2026-12-08): RDP connects, sesman reports a session on
display 10, then the login fails with `error loading libxup.so specified
in xrdp.ini, please add a valid entry like lib=libxrdp-vnc.so or similar`.

This is not a config or missing-module problem. Check, in this order:

- `dpkg -l '*xrdp*'` and `grep "upgrade xrdp" /var/log/dpkg.log` — when
  was xrdp replaced on disk?
- `systemctl status xrdp xrdp-sesman` / `ps -o lstart= -p <pid>` — when
  did the running daemons start? AM5 was still running the pre-upgrade
  daemons from Nov 26 after the Dec 8 upgrade 0.10.6.1-3 -> 0.10.7-1;
  its `xrdp-chansrv` exe shows as `(deleted)`. VM, upgraded identically
  on Dec 7, had restarted its daemons and worked.
- `md5sum /etc/xrdp/xrdp.ini` and `ldd /usr/lib/x86_64-linux-gnu/xrdp/libxup.so`
  — identical/`dlopen`-clean on both servers in this incident.

A long-running xrdp master dlopens the *new* `libxup.so` into the *old*
binary and rejects it (module interface mismatch). Fix on the server
(via the Remmina `sshAM5` tab, wg0 is unaffected):

```bash
xrdp-dis -k   # optional: end the stale display-10 session cleanly
sudo systemctl restart xrdp-sesman xrdp
systemctl status xrdp xrdp-sesman   # start time must be after the upgrade
```

Then reconnect with Remmina RDP; a fresh session is created. Only if
that still fails, check `sudo journalctl -u xrdp -u xrdp-sesman` and
`~/.xorgxrdp.*.log` for `loaded module 'libxup.so' ok, interface size ...`.
