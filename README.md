# HonorTally

A world PvP tracker for **World of Warcraft: Forever**.

HonorTally keeps your honorable kills on screen, logs who you killed and who killed you, tracks kill streaks and multi-kills, and warns you when enemy players (especially the ones on your kill-on-sight list) show up nearby.

## Features

- **On-screen counter:** honorable kills this session, today and lifetime, plus your current streak, today's K/D and an optional daily goal bar. A gunshot plays and a "+1" pops on every kill.
- **Tracker window** (click the box or type `/tally`):
  - **Kills:** victim, level, class, guild, zone, time, and whether you landed the killing blow
  - **Deaths:** who killed you and with what
  - **Enemies:** every enemy player you've seen, with your kills and deaths against each and a one-click KOS button
  - **Stats:** session, today and all-time totals, kills per hour, top zones, kills by class, most-killed players and your nemeses
- **Streaks and multi-kills:** banners for double, triple and quad kills, and for 5, 10, 15, 20 and 25 kill streaks
- **Enemy alerts (open world):** a notice when an enemy player appears, and a loud raid warning for anyone on your KOS list or who killed you in the last 3 days
- **KOS map pins (open world):** when a KOS target or nemesis shows up, HonorTally drops the game's map pin where you spotted them, prints a clickable map link, remembers the spot for `/tally kos list`, and can share the sighting with your party or guild

## Install

1. Download this repo (Code → Download ZIP) and unzip it.
2. Put the `HonorTally` folder in `World of Warcraft/_forever_/Interface/AddOns/`, so the `.toc` file sits at `AddOns/HonorTally/HonorTally.toc`.
3. Fully restart WoW (a `/reload` won't pick up new files).

## Commands

| Command | What it does |
| --- | --- |
| `/tally` | Open or close the tracker window |
| `/tally kills`, `deaths`, `enemies`, `stats` | Open a specific tab |
| `/tally goal <number>` | Daily HK goal bar (0 turns it off) |
| `/tally kos [name]` | Add or remove a player (or your target) on your KOS list |
| `/tally kos list` | Show your KOS list |
| `/tally alerts all / kos / off` | Enemy alerts for everyone, only KOS and nemeses, or none |
| `/tally alertsound on / off` | Sound with enemy alerts |
| `/tally pins on / off` | Map pin where a KOS target or nemesis was spotted (on by default) |
| `/tally pintrack on / off` | Also show the on-screen arrow to that pin |
| `/tally share off / party / guild` | Send sightings to your group or guild; members running HonorTally get an alert with a click-to-pin map link (off by default) |
| `/tally announce on / off` | Streak and multi-kill banners |
| `/tally sound on / off / test / master / sfx` | The kill sound |
| `/tally lock / unlock / show / hide / center / scale <0.5-3>` | The on-screen box |
| `/tally reset` | Reset session and today counts |
| `/tally wipe confirm` | Clear this character's logs and stats |
| `/tally help` | List all commands |

## How it works

WoW: Forever runs on the Midnight client, which blocks addons from the combat log and hides some values ("secret values") in battlegrounds and instances. HonorTally works within those limits:

- **Kill count** comes from the game's own lifetime honorable-kill total, so it's always accurate.
- **Victims** are matched from your killing blows (`PARTY_KILL`), the honor-gain chat line, and enemy deaths seen on nameplates, your target, focus or mouseover.
- **Your killer** comes from the death recap, falling back to the enemy who was last targeting you.
- **Enemy players** are only known once you've targeted, moused over or seen their nameplate, so turning enemy nameplates on helps a lot.
- In battlegrounds, enemy names are hidden from addons, so those kills count but show as "Unknown".
- **Map pins** mark where *you* were when you saw the target (addons can't read enemy positions, so that's within nameplate range of them). Minimap pings are blocked for addons on this client, so it uses the game's own map pin instead. Sharing uses normal addon messages, which the game blocks inside PvP matches and instances, so it only works in the open world.

## Files

| File | Purpose |
| --- | --- |
| `HonorTally.toc` | Addon manifest |
| `Core.lua` | Saved data, events, shared helpers |
| `Tracker.lua` | HK counting, enemy scanning, kill and death detection, streaks, alerts |
| `Pings.lua` | Map pins and group/guild sharing for KOS sightings |
| `Box.lua` | The on-screen counter |
| `Window.lua` | The tracker window |
| `Commands.lua` | Slash commands and KOS list |
| `Media/Intervention.mp3` | Kill sound |
