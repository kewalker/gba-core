# GBA by BitBird

A Game Boy Advance core for Analogue Pocket. Play your GBA cartridges or ROMs
from the SD card. Version **0.8.0**.

## Features

- **Play Cartridge**: insert a Game Pak and play it directly. Saves are
  written back to the cartridge and backed up to the SD card.
- Game saves, real-time clock, Pocket Memories (save states) and sleep/wake.
- **Fast-forward** on X: toggle, hold or always on, at 1.5x, 2x or Max (up to
  about 3.7x), with optional mute.
- **Turbo** on Y: repeats A or B 15 times a second.
- Clock, session-time and total-playtime overlays.
- Docked and handheld picture shapes: native 3:2, wider or taller stretches,
  or a 16:9 zoom that fills a TV.
- Pocket display modes (LCD and CRT looks), and optional Soft or GBA screen
  colors.
- Link cable: trade with a Game Boy Advance, as tested with Pokémon Emerald.

See [known limitations](docs/known-issues.md) for what isn't supported yet.

## Installation

Download `BitBird.GBA_<version>.zip` from
[Releases](https://github.com/kewalker/gba-core/releases), merge it into your
Pocket's SD card, and add your own 16 KiB GBA BIOS and games. Neither is
included. [Installation and controls](docs/installation.md) has the details.

Fast-forward and Turbo can be moved to other buttons in the Pocket's Controls
menu. The TV screen and Handheld screen shapes apply with the Pocket's Display
Mode off.

## Related projects

- **[fsegouin/gba-core](https://github.com/fsegouin/gba-core)** by Florent
  Segouin: a fork for Pokémon RNG manipulation. It adds frame control (freeze
  the game and step it one frame at a time), a frame counter, and for Pokémon
  Ruby, Sapphire, Emerald, FireRed and LeafGreen an RNG advance counter and a
  jump straight to a target advance. It is based on BitBird 0.4.0 and built
  from source. Florent also contributed 0.5.0's fix for dots while
  fast-forwarding.

## Building

Use Python 3.10+ and Quartus Prime Lite 18.1 with Cyclone V support; see the
[build guide](docs/build.md) and [validation](docs/build-validation.md).
To make an install ZIP from a clean checkout:

`python scripts/package-release.py --output build/package-01 --repository-url https://github.com/kewalker/gba-core`

## Credits and acknowledgements

GBA by BitBird was developed with help from the following framework, tools,
hardware documentation and reference projects:

- **Analogue** — [openFPGA framework and core template](https://github.com/open-fpga/core-template), including the Pocket APF shell and host/target bridge used in this project.
- **Intel / Altera** — Quartus tooling, generated FPGA IP and reference/support files included with the project.
- **Martin Korth and GBATEK contributors** — [GBA hardware documentation](https://mgba-emu.github.io/gbatek/) used throughout implementation and compatibility work; thanks also to the maintainers of its Markdown edition.
- **Arm** — ARM7TDMI technical documentation used for instruction behavior and timing research.
- **Jeffrey Pfau and mGBA contributors** — [mGBA](https://github.com/mgba-emu/mgba), consulted for memory, DMA, save-device and power-management behavior.
- **MiSTer GBA contributors, mincer-ray and wolfshow** — [MiSTer GBA](https://github.com/MiSTer-devel/GBA_MiSTer), [mincer-ray's Pocket port](https://github.com/mincer-ray/openfpga-GBA), and [wolfshow's Pocket fork](https://github.com/wolfshow/openfpga-GBA), inspected for architecture, cycle accounting, cache behavior and Pocket integration comparisons.
- **Stephen Stair** — [GBA communication hardware notes](https://www.akkit.org/info/gba_comms.html), consulted for multiplayer work.
- **gbadev / gbadoc contributors** — [sound hardware documentation](https://gbadev.net/gbadoc/audio/sound4.html), consulted for PSG noise behavior.
- **pret and zeldaret contributors** — [pokeemerald](https://github.com/pret/pokeemerald), [pokefirered](https://github.com/pret/pokefirered) and [The Minish Cap reconstruction](https://github.com/zeldaret/tmc), consulted while investigating palette and save compatibility.
- **Alliance Memory** — device data sheets used in Pocket memory-interface timing work.

**AI disclosure:** I used LLMs to help with research and development.
All playtesting on the Analogue Pocket was done by people.

Included framework/IP files retain their original notices. The other projects
above are credited for documented reference use; this does not represent an
endorsement or establish a license for this repository. See
[third-party notices](THIRD_PARTY_NOTICES.md) for component scope and provenance.

## License

Project-authored material is **GPL-3.0-only**. See [LICENSE](LICENSE) and
[license scope](LICENSE-SCOPE.md). Analogue APF and Intel/Altera files retain
their applicable notices and terms. No warranty is provided.
