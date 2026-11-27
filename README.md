# Project Vice

A launcher for VIctory ports: compatibility layers that run an Xbox Series title natively on
Windows from your own dump. It comes set up for
[VIctory-NVIDIA-8GB](https://github.com/Hardrocksnail/VIctory-NVIDIA-8GB), with settings for PCs
with an **8 GB RTX card and about 32 GB of RAM**, and you can connect other ports beside it.

**Not affiliated with Rockstar Games, Take-Two Interactive or NVIDIA. This repository contains no
game files, code or assets: you need your own copy of the title.**

## What it does

- An introduction on the first start (and from ABOUT): what a port is, how to connect one, how to
  set it up and play.
- A library of the ports you connect, with covers, search and a Play, Build or Download button on
  each; the sidebar lists them and the downloads and builds that are running.
- The GAME page: the chosen port's name, your playtime in it, Play, and news and updates: the
  newest commits of your ports (`git fetch` when Project Vice starts, or Check now), with an
  Update button when the chosen port has new ones.
- Connects a port by its GitHub address (cloned into `ports\owner-name` beside Project Vice and
  built) or a folder where you have one; updates it (`git pull`), builds it (`cargo build`) and
  fetches NVIDIA's DLSS files when you ask (the port's `Get-NVIDIA-DLSS.cmd`, from NVIDIA's own
  GitHub). Each runs in a window of its own, which stays open if something goes wrong.
- Starts the title with the settings below. The F1 menu in the game keeps working: its SAVE AND
  RESTART NOW starts the title again through Project Vice.

A port is code that you build and run on your PC: connect only ports whose source you trust.

## What you need

- Windows 10 or 11 (Windows PowerShell 5.1 is part of it), [Git](https://git-scm.com),
  [Rust](https://rustup.rs) and the Visual Studio Build Tools with "Desktop development with C++"
  (to build the layer once).
- An NVIDIA RTX card; DLSS frame generation needs an RTX 40 (2x) or RTX 50 (up to 6x) card and
  *Hardware-accelerated GPU scheduling* on in Windows (Settings, System, Display, Graphics), then a
  restart.
- About 32 GB of RAM, and your own dump of the title's Xbox Series build v1.0.2.1.

## Getting started

1. Download or clone this repository and double-click `ProjectVice.cmd`. The introduction shows
   the rest.
2. LIBRARY: VIctory-NVIDIA-8GB is there; **Download** fetches and builds it. **Connect a port**
   adds another by its GitHub address, or a folder where you have one.
3. SETUP: **Choose...** your `game_scarlett_master.exe`, and if you want DLSS, **Get NVIDIA
   files**. **Build** builds the chosen port again (a few minutes).
4. **PLAY**.

## The settings

| Setting | What it sets in VIctory-NVIDIA-8GB |
|---|---|
| Preset Fast / Balanced / Best quality | DLSS Performance / Quality / DLAA (the scene at 1/2, 2/3 or all of the output) |
| Console profile | `--console series-s` or `series-x` (Series X ran out of RAM with 31 GB and an 8 GB card) |
| Output resolution | `VICTORY_DISPLAY_MODE`; Series X at 1440p or by default: `VICTORY_NATIVE_1440P=1` |
| Frame generation | `VICTORY_FRAMEGEN_X` (2x on RTX 40) |
| 8 GB graphics card fix | `VICTORY_LEVELS_ON_DEMAND=1`, `VICTORY_TEXTURE_ROOM_PERCENT=80` |
| Brighter shadows | `VICTORY_AMBIENT=1` instead of 0.8 (the light estimate where ray tracing doesn't run) |
| Borderless fullscreen | `VICTORY_FULLSCREEN=1` |
| Warm up shaders / build every GPU pipeline | `victory warm --used` / `victory warm` before the title |
| Launch arguments / switches | added to `victory run` / `VICTORY_NAME=value` lines over everything else |
| Caches and saves | `VICTORY_CACHE_DIR` and `VICTORY_DATA_DIR`; by default where the layer's `victory.toml` says |

The rest are the settings of VIctory-NVIDIA's own launcher (`scripts\play-foxhound.ps1`).

## Measured

On one laptop (GeForce RTX 4060 Laptop 8 GB, 8-core Ryzen, 31 GB of RAM, Windows 11), Series S
profile: 12.7 frames a second over the opening cutscenes without DLSS, 11.0 with DLSS Quality, 18
to 25 after the opening, and about 40 shown a second with DLSS frame generation 2x. The first visit
to a place stutters for a minute or two while its pipelines are made; the warm-up settings help.

## Files

- `settings.json` beside `ProjectVice.cmd`: your settings and library; `stats.json`: your
  playtime in each port, and the fps of its last session in the game world (both git-ignored).
- `ports\`: the ports connected by their GitHub address (git-ignored).
- Animations (ABOUT): Like Windows follows Windows' animation effects; On and Off choose for
  Project Vice alone.
- `%LOCALAPPDATA%\ProjectVice\logs\game.err.log`: the title's log of the last start.
- `assets\art`: the pictures of the GAME page, made with AI for Project Vice. Your own pictures
  (SETUP, Pictures: a folder of your choice, or `art` beside `ProjectVice.cmd`) are shown
  instead, on your PC only; their credits go on the ABOUT page. Your own `logo.png` beside
  `ProjectVice.cmd` replaces the corner mark. All of these are git-ignored.
- The window closes as usual; the title's own window may not end the title when closed: STOP does.

## License

GPL-3.0 (see [LICENSE](LICENSE)), as VIctory and VIctory-NVIDIA-8GB.
