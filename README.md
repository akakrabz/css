# tungHop

A Counter-Strike: Source bhop server. This folder is the installer. The server itself is installed to `~/css-server` and runs from there.

## Install

```bash
./install.sh
```

It downloads the game server from Steam (several GB), then adds the plugins, 15 bhop maps and the knife skins. If packages are missing, it prints the command that installs them. When it finishes:

```bash
cd ~/css-server
./start.sh
```

Type `quit` to stop the server.

Set a join password in `~/css-server/config/private.cfg` if you want one. To make yourself admin, join, type `status` in the game console, copy your `[U:1:...]` ID into `config/admins.ini`, and restart the server.

## Changing things

Edit the files in `~/css-server`, then restart the server. The copies in this folder are only the starting settings for a new install.

| File | What it's for |
| --- | --- |
| `settings.conf` | Connection type, slots, start map, tickrate, chat interval |
| `config/server.cfg` | Server name and rules |
| `config/private.cfg` | Passwords |
| `config/admins.ini` | Admins |
| `config/motd.txt` | Welcome screen. The first line is the heading, and the rest is shown as typed. Keep it under about 1,400 characters |
| `config/chat-messages.txt` | Rotating chat messages, one per line |
| `config/skins.txt` | Player skins |
| `config/weapon-skins.txt` | Weapon skin names and order |
| `server/cstrike/addons/sourcemod/configs/shavit-styles.cfg` | Bhop styles |
| `server/cstrike/addons/sourcemod/data/sqlite/` | Records. Back this up |

Running `./install.sh` again upgrades the plugins and scripts, and keeps your settings, records, maps and skins. `./install.sh --reset-config` replaces your settings with the ones in this folder and saves the old ones as `.old` files.

## Commands in `~/css-server`

| Command | What it does |
| --- | --- |
| `./update.sh` | Updates the game server. Do this when CS:S updates, or players can't join |
| `./get-maps.sh search TEXT` | Finds maps on fastdl.me |
| `./get-maps.sh add NAME NAME` | Installs maps |
| `./get-skins.py add NUMBER` | Adds a weapon skin from GameBanana. The number is at the end of its page address |
| `./get-skins.py list` | Lists weapon skins. `remove ID` removes one |
| `./service.sh install` | Runs the server in the background. `remove` undoes it |

## How friends join

With the default `relay` setting, the server prints a line with "FakeIP allocation succeeded" when it starts. Send friends that address. They open the game console and type `connect ADDRESS:PORT`. The address changes every time the server starts.

If no such line appears, set `CONNECT_MODE="direct"` in `settings.conf` and forward UDP port 27015 on your router. If this computer has a firewall, allow UDP 27015 there too. Don't forward TCP 27015, which is the remote admin port.

## In-game commands

| Command | What it does |
| --- | --- |
| `!style` | Choose a bhop style |
| `!r` | Restart the run |
| `!wr` | Show map records |
| `!cp` | Checkpoints. Loading one puts your run in practice mode, except in the Segmented style |
| `!js` | Strafe trainer, gain and sync per jump, SSJ, speedometer, key display |
| `!skins` | Choose weapon and player skins. Everyone sees them |
| `!trail`, `!hidetrails` | Choose a trail, or hide other players' trails |
| `!hide` | Hide other players |
| `!st` | Show the map's invisible triggers |
| `!rtv`, `!nominate` | Vote to change map, or suggest one |
| `!zones` | Admin: set start and end zones on a map that has none |
| `!map NAME` | Admin: change map |

## Faster skin downloads

Maps come from fastdl.me, but it doesn't host skins, so players download those from the game server, which is slow. A Cloudflare tunnel fixes this:

1. In the Cloudflare dashboard, create a tunnel and add a published application. Pick a hostname such as `files.example.com`, and set the service URL to `http://localhost:27080`.
2. In `settings.conf`, set `FASTDL_URL="http://files.example.com"`, then restart the server.
3. Check it: `curl -I http://files.example.com/models/tunghop/butterfly/v.mdl` should answer `200`.

| Answer | What to do |
| --- | --- |
| `301` or `308` | Cloudflare is forcing HTTPS. Turn off "Always Use HTTPS" under SSL/TLS > Edge Certificates. It applies to the whole domain |
| `403` | Cloudflare is blocking the request. Skip Browser Integrity Check for this hostname, and turn off Bot Fight Mode if it's on |
| `404` | That skin isn't installed. `./get-skins.py list` shows what is |
| `502` or `530` | The game server or `cloudflared` isn't running |

With this on, map requests are redirected to fastdl.me. If a player's map downloads fail, set `FASTDL_URL` back to blank.

Only skins and the timer's sounds are shared this way.

## If the server crashes when switching weapons

A CS:S update can break weapon skins until the plugin is updated. To turn them off, move `server/cstrike/addons/sourcemod/plugins/weaponmodels.smx` into the `disabled` folder next to it.

## What's in this folder

| Folder | Contents |
| --- | --- |
| `config/`, `settings.conf` | Starting settings |
| `scripts/` | Scripts copied to `~/css-server` |
| `files/` | The plugin bundle |
| `skins/` | Custom player skins to install, and downloaded skin archives |
| `plugins/`, `build/` | Source of the skin menu, and the script that rebuilds the bundle |

The butterfly knives are from the [Butterfly Knives Pack](https://gamebanana.com/mods/212895) by modderfreak and others.
