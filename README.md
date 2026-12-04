# gloma

A minimal terminal chat for OpenBSD, reachable only over SSH and Tor.
Every login lands directly in the chat. There is no shell.

```
Tor (.onion:22) ─► sshd instance 127.0.0.1:2222 ─► gloma-client (one per session) ─► glomad (hub)
```

- Guests log in with a shared password and pick a name and a color.
- Key users have a fixed, reserved name and color, marked with ✓.
- Chat commands: `/help`, `/online`, `/report <name>`, `/upgrade`, `/exit`
- Messages are kept for 24 hours. New users see the latest 300.

## Join the chat

| | |
|---|---|
| Address | `gloma@glomahb2qo7tsvgijo36qg45oc67lnglcmfljjxpdsaxpina25krx3yd.onion` |
| Password | `gloma` |
| Contact | staat5rat@proton.me |

```sh
torsocks ssh gloma@glomahb2qo7tsvgijo36qg45oc67lnglcmfljjxpdsaxpina25krx3yd.onion
```

Want a fixed name? Type `/upgrade` in the chat, or e-mail **staat5rat@proton.me**
with the name you want, a color (red, green, yellow, blue, magenta, cyan) and your
**public** SSH key (`~/.ssh/….pub`). Never send your private key.

## Files

| File | Installed to | Purpose |
|---|---|---|
| `gloma-client` | `/usr/local/bin/` | Login shell **and** ForceCommand: terms of use, name selection, chat |
| `glomad` | `/usr/local/libexec/` | Hub, runs as `_gloma`, relays messages, stores history and reports |
| `glomactl` | `/usr/local/sbin/` | Admin tool: add/remove key users, read reports |
| `sshd_config_gloma` | `/etc/ssh/` | Separate sshd instance, localhost only, group `gloma` only |
| `rc.glomad` | `/etc/rc.d/glomad` | rc script for the hub |
| `login.conf.gloma` | `/etc/login.conf.d/gloma` | Resource limits for all chat accounts |
| `pf.conf.gloma` | `/etc/pf.conf` (template) | Firewall: only SSH from the LAN gets in |
| `install.sh` | – | Install **and** update |
| `gloma-lockdown` | `/usr/local/sbin/` | Optional: console-only lockdown (no admin SSH, immutable files, securelevel 2) |

## Requirements

OpenBSD (tested with 8.0 on a Raspberry Pi 3), network access, and a user in the
`wheel` group.

```sh
su -
echo 'permit persist :wheel' > /etc/doas.conf     # if doas is not set up yet
exit
doas pkg_add python                               # choose version 3.x
```

`install.sh` installs Tor itself.

## Installation

```sh
git clone <this-repo> gloma && cd gloma
doas sh install.sh staat5rat@proton.me [guest-password]
```

- The first argument is the contact address that `/upgrade` shows.
- The second argument is optional. Without it, the guest password is `gloma`.

At the end the script prints the `.onion` address. You can show it again later
with `doas cat /var/tor/gloma/hostname`.

Local test, without Tor:

```sh
ssh -p 2222 gloma@127.0.0.1
```

## Update

```sh
cd gloma && git pull
doas sh install.sh staat5rat@proton.me
```

The script replaces programs and configuration and restarts the services. It only
changes the guest password if you pass one. The onion key, key users, history and
reports are kept.

## Connecting

**Guests:**

```sh
torsocks ssh gloma@glomahb2qo7tsvgijo36qg45oc67lnglcmfljjxpdsaxpina25krx3yd.onion
```

With Tor Browser running you don't need torsocks:

```sh
ssh -o ProxyCommand="nc -X 5 -x 127.0.0.1:9150 %h %p" gloma@glomahb2qo7tsvgijo36qg45oc67lnglcmfljjxpdsaxpina25krx3yd.onion
```

Windows with PuTTY: proxy type SOCKS 5, `127.0.0.1`, port `9150`,
"DNS name lookup at proxy end: Yes".

**Key users.** Add this to `~/.ssh/config`:

```
Host gloma
    HostName glomahb2qo7tsvgijo36qg45oc67lnglcmfljjxpdsaxpina25krx3yd.onion
    User g_<name>
    IdentityFile ~/.ssh/gloma_<name>
    IdentitiesOnly yes
```

Then `torsocks ssh gloma` is enough. Use a **separate** key for gloma, not your
admin key, otherwise both identities can be linked.

## Administration

```sh
doas glomactl add <name> <color> <public-key-file>   # add a key user
doas glomactl del <name>
doas glomactl list
doas glomactl reports                                 # /var/gloma/reports/report.json
doas glomactl clear-reports                           # archive reports, start a fresh list
rcctl check glomad gloma_sshd tor
grep -E 'glomad|gloma-client' /var/log/messages | tail
```

Colors: red, green, yellow, blue, magenta, cyan

Adding a key user, for example yourself:

```sh
# client (Linux)
ssh-keygen -t ed25519 -f ~/.ssh/gloma_<name> -C gloma
scp ~/.ssh/gloma_<name>.pub <admin>@<server>:

# server
doas glomactl add <name> red ~/gloma_<name>.pub && rm ~/gloma_<name>.pub
```

## Custom onion address with a prefix (optional)

Use [mkp224o](https://github.com/cathugger/mkp224o) on any Linux machine.
5 characters take seconds, 7 characters take hours.

```sh
apt install -y build-essential autoconf libsodium-dev git    # or dnf: gcc make autoconf libsodium-devel git
git clone https://github.com/cathugger/mkp224o.git && cd mkp224o
./autogen.sh && ./configure && make
./mkp224o -n 1 -d keys gloma
base64 -w0 keys/gloma*.onion/hs_ed25519_secret_key; echo
```

Paste the Base64 text **only** into the server terminal, never into chats or tickets:

```sh
umask 077; cat > ~/k.b64                 # paste, Enter, Ctrl+D
tr -d '[:space:]' < ~/k.b64 > ~/k.clean  # must be 128 characters: wc -c ~/k.clean
doas rcctl stop tor
doas rm -rf /var/tor/gloma
doas install -d -o _tor -g _tor -m 700 /var/tor/gloma
openssl base64 -d -A -in ~/k.clean | doas tee /var/tor/gloma/hs_ed25519_secret_key >/dev/null
doas chown _tor:_tor /var/tor/gloma/hs_ed25519_secret_key
doas chmod 600 /var/tor/gloma/hs_ed25519_secret_key      # must be 96 bytes
doas rcctl start tor && sleep 5 && doas cat /var/tor/gloma/hostname
rm ~/k.b64 ~/k.clean
```

Delete the `mkp224o` directory afterwards. Encrypted backup of the key:

```sh
doas pkg_add gnupg
export GPG_TTY=$(tty)
doas cat /var/tor/gloma/hs_ed25519_secret_key | gpg -c -o ~/gloma-key.gpg
```

## Hardening the server

Install and test your admin key **first**, or you will lock yourself out:

```sh
# client
ssh-copy-id <admin>@<server>
ssh <admin>@<server>                      # must work without a password

# server
doas sh -c 'printf "PermitRootLogin no\nPasswordAuthentication no\nKbdInteractiveAuthentication no\nAllowUsers <admin>\n" >> /etc/ssh/sshd_config'
doas sshd -t && doas rcctl reload sshd
```

Keep your current session open and test in a second terminal.

Firewall (adjust `lan = ...` in `pf.conf.gloma` to your network first):

```sh
doas cp /etc/pf.conf /etc/pf.conf.orig
doas install -m 600 pf.conf.gloma /etc/pf.conf
doas pfctl -nf /etc/pf.conf && doas pfctl -f /etc/pf.conf
```

Keep the system up to date:

```sh
doas syspatch && doas pkg_add -u          # after kernel patches: doas reboot
```

## Lockdown: local console only (optional)

After installing and testing, run this **at the local console** (it refuses to
run over SSH):

```sh
doas sh gloma-lockdown lock
```

It turns off the admin sshd, `smtpd` and `sndiod`, removes Tor's local SOCKS
port, installs a firewall that lets nothing in and keeps the chat accounts and
the hub off the network (and the whole machine off the local network except
for DHCP/DNS), marks programs and configs immutable (`schg`) and raises
`securelevel` to 2 on every boot. Even root cannot change gloma, the configs
or the firewall while the system runs.

To change anything (updates, new key users):

```
boot> set tty fb0          # only if the console is on HDMI
boot> boot -s
# fsck -p && mount -uw / && mount -a
# /usr/local/sbin/gloma-lockdown unlock
# sh /etc/netstart          # if you need the network, e.g. for syspatch
  ... make your changes ...
# reboot                    # the system locks itself again
```

Put the server into an isolated network if you can, e.g. the FRITZ!Box
"guest access on LAN 4" (without the terms-of-use login page).

## Security model

- **No way out to a shell.** `gloma-client` is both the login shell and the
  ForceCommand. When it ends, the SSH session ends. Ctrl-C/Z/\\ are ignored
  (curses raw mode).
- **The kernel decides identity.** The hub reads the uid of the connected process
  (`SO_PEERCRED`). The uid of `gloma` means guest, a uid listed in
  `/etc/gloma/registry` means key user. A tampered client cannot pose as a key user.
- **Two-stage pledge/unveil.** After start the client only sees terminfo,
  `/etc/gloma/contact` and the hub socket. Once the terminal is set up it runs
  under `pledge("stdio tty")`: no files, no exec, no fork, no network.
  The hub may only write to `/var/gloma/reports` and `/var/gloma/history` and
  read the registry.
- **Isolated Python.** `python3 -I`, empty environment, only a validated `TERM`.
- **Terminal injection.** Hub and client both strip control characters
  (ESC, BEL, bidi overrides, …).
- **Tor only.** The chat sshd listens on 127.0.0.1:2222 only and has its own host
  keys. The regular sshd has `DenyGroups gloma`.
- **Limits.** 300 characters per message, 5 messages per 5 s, at most 200
  connections, 120 s to get from connect to a chosen name, 1 report per 30 s per
  user and 30 per hour in total, at most 1000 stored reports, at most 2 combining
  marks per character, a login class without core dumps.
- **Flood protection.** The onion service uses Tor's proof-of-work defense
  (`HiddenServicePoWDefensesEnabled`) if the installed Tor supports it.
- **Look-alike names.** Registered key users get a ✓ that guests cannot type.
- **Storage.** Messages are kept for 24 h (`/var/gloma/history/history.json`,
  `_gloma` only, max. 3000) and then deleted. A report saves the last 10 messages
  to `report.json`.
- **Logs.** `gloma-client` only logs start, result and uid to syslog, no names and
  no messages.

## Known limitations

- Guests share a public password. Individual guests cannot be blocked at SSH level,
  because over Tor everyone comes from 127.0.0.1.
- The SD card is not encrypted. Anyone with physical access can copy the onion key.
- There are no moderation tools yet (deleting messages, kicking users).

## License

ISC, see `LICENSE`.
