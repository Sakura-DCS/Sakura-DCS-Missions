# Sakura DCS Missions

**English** · [简体中文](README.zh-CN.md)

[Server website](https://dcs.romimax.com/) · [Tactical map](https://dcs.romimax.com/tactical) · [Sakura DCS](https://github.com/Sakura-DCS)

## Operation Iron Coast

Fly for Blue against Red AI on the Caucasus map. Blue starts with 11 airfields. Take the other 10 in any order to win. You can fly solo, though we recommend a group of 2–5.

Pick an open Blue airfield or start aboard USS Stennis. Once you capture an airfield, you can start your next flight there. If you split up, each airfield has its own capture timer.

[Campaign guide](IronCoast/README.md) · [Flight reference and radio frequencies (Chinese)](IronCoast/FLIGHT.md)

## Looking for PvP?

[Faultline](https://github.com/Sakura-DCS/Sakura-DCS-Faultline) has its own repository. You can join either side, and both have AI support. Red starts with 10 airfields in the west and needs to take Vaziani. Blue starts with 11 in the east and needs to take Anapa-Vityazevo. The first side to capture the opposing home base wins.

[Faultline server setup](https://github.com/Sakura-DCS/Sakura-DCS-Faultline#server-setup)

## Working with the source

[IronCoast/](IronCoast/) contains the Lua scripts, configuration and tests. [Coastline/](Coastline/) is a separate campaign. Both builds write `Caucasus-Coastline-2-5.miz`, so keep their output directories separate.

The Iron Coast simulations use Python 3 and Lupa's Lua 5.1 runtime. You can run them without DCS from the root of this repository.

```sh
python -m pip install lupa
python IronCoast/tests/run.py --source-only
```

## Building and hosting Iron Coast

We publish the mission source here. To build a `.miz` file, you need Rust and access to our private server repository for the packer and configuration. Put this checkout in `missions/` and the server checkout in `services/`. Run this command from their parent directory.

```sh
cargo run --locked --manifest-path services/backend/Cargo.toml --bin pack -- missions/IronCoast services/server/config ./Caucasus-Coastline-2-5.miz
```

1. Copy `Caucasus-Coastline-2-5.miz` to `Saved Games/<server>/Missions/`. Keep the filename so the server hook recognises the mission.
2. On the multiplayer host, put [CoastlineSlots.lua](IronCoast/hooks/CoastlineSlots.lua) in `Saved Games/<server>/Scripts/Hooks/`. It keeps players on Blue, even if DCS shows Red in the coalition picker.

Players can join without installing the hook. See the [host notes (Chinese)](IronCoast/docs/DEVELOPMENT.md#主机与客户端) for server settings.
