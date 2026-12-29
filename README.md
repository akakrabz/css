# tungHop

A Counter-Strike: Source bhop server that installs with one command. It comes with:

- a bhop timer with 11 styles, records, ranks and replays
- 15 bhop maps, with thousands more a command away
- checkpoints, a strafe trainer, trails, player models, and weapon skins you can add
- a chat message on each map with its bonuses and stages, and the commands to get to them
- colored chat, with admin roles, player tags and gradients
- an admin menu for kicking, banning, muting and moving players
- a stack of dumb welcome screens, with a separate one for staff
- a small website, at [tunghop.rizzfox.com](https://tunghop.rizzfox.com)

**This folder is the installer.** The server itself goes to `~/css-server` and runs from there.

**Contents:** [Set it up](#set-it-up) · [Speed up skin downloads](#speed-up-skin-downloads) · [Run it in the background](#run-it-in-the-background) · [Make it yours](#make-it-yours) · [Chat tags and colors](#chat-tags-and-colors) · [Welcome screens](#welcome-screens) · [Maps](#maps) · [Skins](#skins) · [Player commands](#player-commands) · [Admins](#admins) · [Website](#website) · [Docker](#docker) · [Update and back up](#update-and-back-up) · [Fix problems](#fix-problems) · [What's in this folder](#whats-in-this-folder)

## Set it up

You need a 64-bit Linux computer. The download is several GB.

### 1. Install

In this folder, run:

```bash
./install.sh
```

If something is missing, it stops and prints the command that installs it. Run that, then run `./install.sh` again.

### 2. Start the server

```bash
cd ~/css-server
./start.sh
```

Leave the terminal open. To stop the server, type `quit`. To restart it, stop it and run `./start.sh` again.

### 3. Join it

When the server starts, look for a line that says `FakeIP allocation succeeded`. The address in it is what you and your friends use to join.

1. In CS:S, turn on the console under **Options > Keyboard > Advanced**, then press `~` to open it.
2. Type `connect`, the address, and the password if you set one:

   ```
   connect 169.254.1.2:12345; password YOUR_PASSWORD
   ```

Use this address even on your own computer. Your home IP doesn't work. The address changes every time the server starts. If that line never appears, see [Fix problems](#fix-problems).

### 4. Make yourself the Owner

1. While you're on the server, type `status` in the game console. Find your name and copy the ID next to it, which looks like `[U:1:12345678]`.
2. Add this line to `~/css-server/config/admins.ini`, with your own ID:

   ```
   "[U:1:12345678]"   "@Owner"
   ```

3. Restart the server and join again. Type `!admin` in chat to open the admin menu.

That's all you need to play. The next two sections are optional, but worth doing.

## Speed up skin downloads

Players get maps from fastdl.me, which is fast. Skins come from your own server, which is slow unless you do this.

The Cloudflare side is ready: a tunnel called `tunghop` sends `files.rizzfox.com` to the computer that runs the server. You only need to connect it, on that computer.

1. In the [Cloudflare dashboard](https://dash.cloudflare.com/), go to **Networking > Tunnels > tunghop > Overview** and copy the **Tunnel token**. Keep it private, because anyone who has it can run your tunnel.
2. Install `cloudflared` and connect it, with your token in place of `YOUR_TOKEN`:

   ```bash
   sudo pacman -S cloudflared
   sudo cloudflared service install YOUR_TOKEN
   ```

   On a distro without `pacman`, get `cloudflared` from [Cloudflare's downloads](https://pkg.cloudflare.com/). If you've done this step before and the tunnel is off, start it with `sudo systemctl enable --now cloudflared`.

3. In `~/css-server/settings.conf`, set this line. Use `http`, not `https`.

   ```
   FASTDL_URL="http://files.rizzfox.com"
   ```

4. Restart the server, then check that it works:

   ```bash
   curl -I http://files.rizzfox.com/sound/shavit/wr_1.mp3
   ```

The first line of the answer tells you how it went:

| Answer | What it means |
| --- | --- |
| `200` | It works |
| `301` or `308` | Cloudflare is forcing HTTPS. Turn off **Always Use HTTPS** under **SSL/TLS > Edge Certificates**. This affects the whole domain |
| `403` | Cloudflare is blocking the download. In the dashboard, under **Rules**, add a Configuration Rule for `files.rizzfox.com` that turns off **Browser Integrity Check** |
| `404` | The timer's sounds are missing. Run `./install.sh` again |
| `502` or `530` | The game server or `cloudflared` isn't running |

The tunnel only carries skins and sounds. Players still join with the address from step 3 of the setup.

## Run it in the background

This keeps the server running without a terminal, and starts it when you log in:

```bash
cd ~/css-server
./service.sh install
```

| To do this | Run this |
| --- | --- |
| See the address to join | `journalctl --user -u css-server \| grep FakeIP \| tail -1` |
| Watch what the server prints | `journalctl --user -u css-server -f` |
| Restart it, for example after changing a setting | `systemctl --user restart css-server` |
| Stop it | `systemctl --user stop css-server` |
| Keep it running while you're logged out | `loginctl enable-linger` |
| Go back to starting it yourself | `./service.sh remove` |

## Make it yours

Edit the files in `~/css-server`, then restart the server. If you make a typo, `start.sh` usually tells you which file it's in.

> The copies in this folder are only the starting settings. Keep passwords and tokens in `~/css-server`, so they don't end up on GitHub.

| To change | Edit |
| --- | --- |
| Slots, start map, tickrate, how players connect | `settings.conf` |
| Join password | `config/private.cfg` |
| Server name and rules | `config/server.cfg` |
| Welcome screens | `config/motd.txt`, `config/motds/`, `config/motd-bottom.txt`, `config/motd-staff.txt` |
| Discord link | `config/chat-messages.txt`, `config/motd-bottom.txt` and `site/public/index.html` |
| Messages the server posts in chat | `config/chat-messages.txt` |
| How often it posts them | `CHAT_INTERVAL` in `settings.conf` |
| Chat colors, and the `tungHop »` in front of messages | `config/chat-style.txt` |
| Who is an admin | `config/admins.ini` |
| What each admin role can do, and its tag | `config/roles.txt` |
| Tags for specific players | `config/tags.txt` |
| Rank titles, such as `[#1]` and `[Expert]` | `config/chat-titles.cfg` |
| Color names and gradients | `config/colors.txt`, `config/gradients.txt` |
| Names and order of weapon skins in the menu | `config/weapon-skins.txt` |
| The tungHop page of the admin menu | `config/admin-menu.cfg` |
| Bhop styles | `server/cstrike/addons/sourcemod/configs/shavit-styles.cfg` |

## Chat tags and colors

A tag such as `[Bhop God]` shows before a player's name in chat.

**In game**, as an Admin or Owner:

| Command | What it does |
| --- | --- |
| `!settag` | Opens a menu. Pick a player and a color, then type the tag in chat |
| `!settag Kiwi pink Bhop God` | Does it in one go. Put the name in quotes if it has spaces |
| `!removetag Kiwi` | Removes the tag |
| `!colors` | Shows every color and gradient |

You can use a Steam ID in place of the name, which also works for players who are offline.

**From a file:** add a line to `~/css-server/config/tags.txt`, then type `!reloadtags` in game. Tags given in game are saved here too.

```
// STEAM_ID     | color     | tag
[U:1:12345678] | pink      | Bhop God
[U:1:23456789] | FF8800    | Mapper
[U:1:34567890] | rainbow   | Speedrunner
[U:1:45678901] | pink-blue | Strafe King
[U:1:56789012] | white     | {red}Two {blue}Tone
```

Each player can have one tag, with up to 24 letters. The color can be:

| Kind | Examples |
| --- | --- |
| A name | `pink`, `red`, `orange`, `gold`, `yellow`, `lime`, `green`, `mint`, `teal`, `sky`, `blue`, `purple`, `lavender`, `white`, `gray` |
| Any web color code | `FF8800`. Search for "color picker" to find one |
| A ready-made gradient | `rainbow`, `sunset`, `fire`, `candy`, `galaxy`, `ocean`, `ice`, `toxic` |
| Your own gradient | `pink-blue`, or up to 8 colors, such as `FF8800-gold-white` |
| Different colors in one tag | Put `{color}` before each part, as in the last example above |

Admin role tags work the same way. Set their color in the last column of `config/roles.txt`.

Color names also work in `chat-messages.txt` and `chat-titles.cfg`: write `{pink}` before the text you want to color. Gradients only work in tags. They get less smooth in long messages, because the game limits how long a message can be.

## Welcome screens

Everyone who joins gets the next welcome screen. The order changes with each map.

| File in `config/` | What it is |
| --- | --- |
| `motd.txt` | The normal one, with the bunnies |
| `motds/` | The others. Add a `.txt` file to add one, delete a file to remove it |
| `motd-bottom.txt` | The commands and Discord link under each of them |
| `motd-staff.txt` | What Mods, Admins and Owners get instead |

In each file, the first line is the heading and the rest is shown exactly as you type it. Keep each under about 1,000 characters. If one is too long, `start.sh` says so and skips it.

`!motd` shows another one, and `!staff` shows the staff one again.

## Maps

Run these in `~/css-server`, then restart the server:

```bash
./get-maps.sh search lego                    # find maps by name
./get-maps.sh add bhop_badges bhop_exodus    # install maps by exact name
./get-maps.sh random 50                      # install 50 random bhop maps
./get-maps.sh random 20 surf_                # or 20 random surf maps
```

`random` only picks maps that have ready-made timer zones, and skips downloads over 100 MB. You can press Ctrl-C at any time and keep what you have.

Maps come from [fastdl.me](https://fastdl.me/), which has thousands. You can browse them in [its list](https://main.fastdl.me/69.html). Your server needs its own copy of every map it runs, and players then download that map from fastdl.me when they join. The timer needs a start and end zone on each map, and downloads ready-made ones for many of them. If a map has none, the script tells you. Join as the Owner, load the map with `!map NAME`, and draw the zones with `!zones`.

## Skins

**Weapons and knives:** none are installed to start with. You can add them from [GameBanana](https://gamebanana.com/games/2). Use the number at the end of the skin's page address, then restart the server:

```bash
./get-skins.py add 212871                    # add a skin
./get-skins.py add 212871 "My Karambit"      # add it with your own name
./get-skins.py list                          # show what's installed
./get-skins.py remove SKIN_ID                # remove one, using an ID from the list
```

If the author hasn't said that others may change and share the skin, the script asks whether you have permission.

**Player models** take a few more steps, which are explained at the top of `config/skins.txt`.

In game, everyone picks their skins with `!skins`.

## Player commands

Type these in chat. Use `/` in place of `!` to hide the command from other players.

| Command | What it does |
| --- | --- |
| `!r` | Restart your run |
| `!style` | Choose a style: Normal, Sideways, W-Only, Scroll, 400 Velocity, Half-Sideways, A/D-Only, Segmented, Low Gravity, Slow Motion or TAS |
| `!zonelist` | Show the map's start, end, bonuses and stages, with the command for each. You also see this when you join and on each new map |
| `!b 1`, `!m` | Go to a bonus, or back to the main map |
| `!s 1`, `!end` | Go to a stage, or to the end. This stops your run |
| `!cp` | Checkpoints. Loading one puts your run in practice mode, except in the Segmented style |
| `!js` | Strafe trainer, sync, speed and jump stats |
| `!hud` | Choose what shows on your screen |
| `!wr`, `!rr` | Records on this map, or the newest records on the server |
| `!top`, `!rank` | The best players, or your own rank |
| `!ranks` | Choose a chat title you've earned |
| `!replay` | Watch a replay |
| `!skins`, `!trail` | Change your weapon, player model or trail |
| `!hide`, `!hidetrails` | Hide other players, or their trails |
| `!st` | Show the map's invisible triggers |
| `!nc` | Fly through walls. This stops your run |
| `!spec`, `!goto NAME` | Spectate, or teleport to a player |
| `!rtv`, `!nominate` | Vote for a new map, or suggest one |
| `!motd` | Show another welcome screen |
| `!admins` | Show which admins are online |

## Admins

There are three roles. Each one shows as a tag in chat.

| Role | Can do |
| --- | --- |
| **Mod** | Kick, mute, start votes, and move or respawn players |
| **Admin** | All of that, and also ban, slay, change the map, give tags, and change a player's speed, health or weapons |
| **Owner** | Everything, including map zones, records and server settings |

To add someone, put their Steam ID and `@Mod`, `@Admin` or `@Owner` in `config/admins.ini`, the same way you added yourself. Only make people you fully trust an Owner.

`!admin` opens a menu that covers most things. These also work in chat:

| Command | What it does |
| --- | --- |
| `!kick NAME` | Kick a player |
| `!ban NAME MINUTES REASON` | Ban a player. `0` minutes is forever |
| `!mute NAME`, `!gag NAME` | Block their voice, or their chat |
| `!bring NAME` | Move a player to you |
| `!send NAME OTHER` | Move a player to another player |
| `!respawn NAME`, `!forcespec NAME` | Respawn a player, or move them to spectators |
| `!setspeed NAME 1.5`, `!hp NAME 100` | Change their speed or health |
| `!saveloc`, `!tploc NAME` | Save the spot you're standing on, then send a player to it |
| `!map NAME` | Change the map |
| `!zones` | Owner only: edit the map's timer zones |
| `!who` | Show everyone's admin powers |
| `!staff` | Show the staff screen |

`NAME` can be part of a player's name, `@me` for yourself, or `@all` for everyone. For the full list, type `sm_help` in the game console.

- **Runs stay fair.** Moving a player, or changing their speed, health, size or god mode, stops their run so it can't become a record. Using one of these on `@all` stops everyone's.
- **Bans:** permanent bans are kept. Bans with a time limit end if the server restarts.

## Website

[tunghop.rizzfox.com](https://tunghop.rizzfox.com) is one page: `site/public/index.html`. Edit it, then put it online:

```bash
./site/publish.sh
```

The first time, this opens your browser to sign in to Cloudflare. It needs Node.js.

- **The join address** updates itself. The server sends it to the site when it starts, and the page says the server is off when it stops. This doesn't need the tunnel.
- **The key** that allows this is in `~/css-server/config/site-key.txt`. It only works for changing that address. Don't share it or put it in this folder. If you lose it, run `./site/new-key.sh`, then `./site/publish.sh`.
- **The password** is written in the page. Anyone who opens the page can see it. If you change it in `config/private.cfg`, change it here as well.

## Docker

There's a ready-made stack for this server in [server-files](https://github.com/akakrabz/server-files), under `stacks/tunghop`. It runs from `/srv/css-server` on the Docker host, which is a normal install like the one in `~/css-server`: edit the files there and restart the stack in Dockhand. It builds from the `master` branch of this repo, so push your changes here first. Its guide is `docs/tunghop.md`.

## Update and back up

**Update when CS:S gets an update**, or players won't be able to join. Stop the server, then run this in the installer folder:

```bash
./install.sh
```

It updates the game and the plugins, and keeps your settings, records, maps and skins. To update only the game, run `./update.sh` in `~/css-server` instead.

To go back to the starting settings, run `./install.sh --reset-config`. Your old files are kept next to the new ones, with `.old` at the end.

**Back up** your settings, tags, records, replays and bans with the server stopped:

```bash
tar -czf ~/tunghop-backup.tar.gz -C ~/css-server \
  settings.conf config skins \
  server/cstrike/addons/sourcemod/data \
  server/cstrike/cfg/banned_user.cfg server/cstrike/cfg/banned_ip.cfg
```

To restore a backup, stop the server and unpack it over the install:

```bash
tar -xzf ~/tunghop-backup.tar.gz -C ~/css-server
```

The backup contains your passwords, so keep it private.

## Fix problems

| Problem | What to do |
| --- | --- |
| The installer says packages are missing | Run the command it prints. On Arch and CachyOS, the `[multilib]` repo must be on in `/etc/pacman.conf` |
| The game download stops or fails | Run `./install.sh` again. It continues where it left off |
| `start.sh` stops with an error | The message names the file and what's wrong with it. Fix it and start again |
| There's no `FakeIP allocation succeeded` line | Set `CONNECT_MODE="direct"` in `settings.conf` and forward **UDP** port 27015 on your router. Friends then join with your public IP address and `:27015`. Allow UDP 27015 in your firewall too, if you have one. Never forward TCP 27015, which is for remote admin |
| `Connection failed after 4 retries` | You used your home IP or an old address. Use the newest `FakeIP allocation succeeded` address, with its port |
| The server says `setting tickrate to 66.7` | The 100-tick plugin didn't load, usually after a CS:S update. Run `./install.sh` again. If it stays at 66.7, the plugin needs an update: see `build/build-tickrate.sh` |
| The website shows an old address, or says the server is off when it isn't | Look for a line starting with `Website:` where the server is running. It says what went wrong |
| Friends suddenly can't join | The address changes when the server restarts, so send them the new one. If CS:S just updated, [update the server](#update-and-back-up) too |
| `!admin` does nothing | Check your ID in `config/admins.ini`, and that the line doesn't start with `//`. Then restart the server |
| The timer doesn't start on a map | The map has no zones. As the Owner, add them with `!zones` |
| Skins download slowly, or show up as errors | Go through the check in [Speed up skin downloads](#speed-up-skin-downloads) |
| Players can't download maps | Set `FASTDL_URL=""` in `settings.conf` and restart. If maps work after that, the tunnel is the problem |
| A welcome screen never shows up | Its file is too long. `start.sh` prints a warning when it is |
| The server crashes when someone switches weapons | A CS:S update can break weapon skins. Remove yours with `./get-skins.py remove SKIN_ID` and restart. Once there are none, the plugin behind them turns itself off |

## What's in this folder

| Path | What it is |
| --- | --- |
| `install.sh` | Installs or updates the server |
| `settings.conf`, `config/` | Starting settings for a new install |
| `scripts/` | The scripts that go in `~/css-server` |
| `files/` | The ready-built plugins |
| `skins/` | Player models to install |
| `plugins/`, `build/` | Source code of the tungHop plugins, and the scripts that rebuild everything in `files/` |
| `site/` | The website, and the script that publishes it |

To install somewhere other than `~/css-server`, run `./install.sh /some/folder`. To remove the server, run `./service.sh remove` if you set it up to run in the background, then delete `~/css-server`. That also deletes all records, so back up first if you want them.

## Credits

tungHop is built on other people's work:

- [Metamod:Source](https://github.com/alliedmodders/metamod-source) and [SourceMod](https://github.com/alliedmodders/sourcemod), the plugin system
- [bhoptimer](https://github.com/shavitush/bhoptimer), the timer, styles, ranks and replays
- [JumpStats](https://github.com/KawaiiClan/bhop-get-stats) and [DynamicChannels](https://github.com/Vauff/DynamicChannels), the strafe trainer and jump stats
- [RNGFix](https://github.com/jason-e/rngfix), [mpbhops_but_working](https://github.com/rtldg/mpbhops_but_working) and [Tickrate Enabler](https://github.com/Ballganda/css-tickrate_enabler), movement fixes and 100 tick
- [Trails Chroma](https://github.com/Nickelony/Trails-Chroma) and [Showtriggers](https://github.com/ecsr/showtriggers)
- [SM-WeaponModels](https://github.com/Andersso/SM-WeaponModels), weapon skins
- [ExtraCommands](https://github.com/srcdslab/sm-plugin-ExtraCommands) and [Teleport](https://github.com/srcdslab/sm-plugin-Teleport), extra admin commands
- [REST in Pawn](https://github.com/ErikMinekus/sm-ripext), which downloads the ready-made zones
- Maps from [fastdl.me](https://fastdl.me/)
