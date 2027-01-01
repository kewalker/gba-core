# Changelog

## 0.8.1 — 2027-01-01

- **ROM hack clocks**: games that use their own clock code now get a working
  clock. Seen with Pokémon Radical Red 4.1. Before, the clock only worked in
  games containing Nintendo's own clock library.
- **Installation guide**: the core needs Pocket firmware 1.2 or later; the
  guide said 1.1.

Saves, settings, Memories and sidecars from 0.8.0 carry over unchanged.

## 0.8.0 — 2026-12-29

- **Faster fast-forward in busy scenes**: the core now fetches game code
  faster. In a simulated test of a busy Mother 3 scene, Max went from about
  2.3x to 2.6x. Normal speed looks the same.
- **Accuracy**: DMA from the cartridge now behaves as on a GBA, including reads
  of the save chip. In the public mGBA test suite, DMA went from 1,112 to all
  1,244 tests and memory from 1,474 to 1,510 of 1,552.

Saves, settings, Memories and sidecars from 0.7.0 carry over unchanged.

## 0.7.0 — 2026-12-26

- **More accurate timing**: timers, interrupts and instructions now run much
  closer to a real GBA. In the public mGBA test suite, instruction timing went
  from 738 to 1,802 of 2,020 tests and timer interrupts from 0 to 84 of 90.
- **Faster in busy scenes**: a larger game cache and the new timing keep
  fast-forward closer to its set speed and drop fewer frames at normal speed.
- **GBA screen colors**: a new Colors option imitates the original GBA screen.
  Soft is still there; if you used Soft Colors, choose it again under Colors.
- **Save warning**: "Save failed!" appears on screen when a save doesn't reach
  the cartridge.
- **Fast-forward is now a toggle by default**: press X to turn it on, again to
  turn it off. If you've used the core before, your saved setting is kept.
- **Fast-forward fix**: ending fast-forward could, rarely, make a game compute
  a wrong value.
- **Tidier menu and ZIP**: shorter setting names, and only the Pocket's own
  folders at the top of the ZIP.

Saves, Memories and sidecars from 0.6.0 carry over unchanged.

## 0.6.0 — 2026-12-23

- **Cartridge clock (Play Cartridge)**: the game's clock now starts from the
  cartridge's own clock chip, read once at launch, so in-game time matches
  the Pocket's own cartridge mode. Seen with Pokémon Emerald across relaunches.
  If the cartridge's clock battery is dead, BitBird keeps its own clock as
  before (seen with Pokémon Ruby). The cartridge's clock is only read, never
  written.
- **Memories keep your newest save**: loading a Memory no longer replaces the
  game's save with the older one stored in the Memory. Before, in a game
  loaded from the SD card, loading an older Memory and quitting overwrote the
  `.sav` with that older save. A save you make in the game after loading an
  older Memory still replaces the newer one, as on a real cartridge.
- **Fast-forward black screen**: fixed a black screen that could last until
  reset after an area change with fast-forward on, seen in Golden Sun when
  leaving a town. The game kept running underneath. Whether it happened
  depended on the build.
- **Reliability**: display settings now reach the video renderer through
  synchronizers, and every synchronizer is built from ordinary registers, so
  these signals no longer depend on how a build happens to be laid out.
- **Accuracy**, from public GBA test suites: DMA to ROM, save or unused
  addresses completes instead of stopping the game; DMA from addresses that
  do not answer repeats the last value read; byte writes to palette, VRAM and
  OAM behave as on a GBA; the top 32 KiB of VRAM mirrors the sprite area;
  DMA can read OAM; one CPU instruction form reads the PC as +12.
- **Link cable**: the link now reconnects after sleep or loading a Memory once
  the game sets up the port again. This passed simulation but has not been
  tested on hardware.

If a cartridge fails to start ("bad header"), saves load wrongly or a save
lands in `Saves/gba/BitBird.GBA/<CODE>-unsaved.sav`, clean the cartridge's
contacts first: in testing, dirty contacts caused all three.

Saves, settings, Memories and sidecars from 0.5.3 carry over unchanged.

## 0.5.3 — 2026-12-21

- **Cartridge saves**: fixed saves never reaching some 128 KiB Flash
  cartridges, seen with Pokémon Ruby. The core read the save chip's ID faster
  than the game does, took it for an unsupported chip and saved to
  `<CODE>-unsaved.sav` on the SD card instead. It now reads the ID with the
  game's own timing.
- **Quitting after a failed cartridge write**: no longer ends with a framework
  error. A cartridge the core cannot write is not retried when you quit; its
  save is already in `<CODE>-unsaved.sav`.

If a cartridge game's recent progress is missing, check
`Saves/gba/BitBird.GBA/` for `<CODE>-unsaved.sav`: it holds the last session
the core could not write to the cartridge.

Saves, settings and sidecars from 0.5.2 carry over unchanged.

## 0.5.2 — 2026-12-19

- **Cartridge saves**: fixed saves failing, with an error on quit, when the SD
  card didn't have the core's backup folder yet.

Saves, settings and sidecars from 0.5.1 carry over unchanged.

## 0.5.1 — 2026-12-17

Play Cartridge fixes.

- **Quitting after a save**: quitting or putting the Pocket to sleep right
  after saving on a cartridge no longer ends with "Core won't enter reset"
  or "Error while stopping FPGA core".
- **Classic NES Series cartridges**, such as The Legend of Zelda, now start
  instead of staying on a black screen after the Game Boy logo.

Saves, settings and sidecars from 0.5.0 carry over unchanged.

## 0.5.0 — 2026-12-13

Faster fast-forward, cleaner fast-forward pictures and better sound.

- **Faster fast-forward**: the core runs at 61.44 MHz instead of 39.9 MHz,
  raising Max's ceiling from about 2.4x to about 3.7x normal speed. Normal
  speed is unchanged, and how fast Max runs still depends on the game.
- **Cleaner fast-forward pictures**: a colour gradient a game draws by
  rewriting one palette entry every line (Final Fantasy I's menus) no longer
  bands, and scrolling no longer leaves stray dots (thanks to Florent
  Segouin, PR #2).
- **Better sound**: sampled sound (most music and voices) now plays at the
  GBA's level against the tone channels, fixing a mix where the tones were
  too loud; the output has headroom instead of running at full scale, so it
  is quieter and no longer clips; and a low-pass filter smooths the output
  before the Pocket's 48 kHz audio, removing grit and harshness.
- **Core list**: the core's description now says it plays GBA cartridges as
  well as ROMs from the SD card.

After updating, load the core fresh instead of resuming from sleep.

Saves, settings and sidecars from 0.4.0 carry over unchanged.

## 0.4.0 — 2026-12-04

Picture shape settings, fast-forward modes and a turbo button.

- **Docked aspect**: Native 3:2 (default), Wide 5:3, Stretch 16:9 (fills a
  TV, slightly wide) or Zoom 16:9 (fills a TV at the correct shape by
  trimming 12 lines from the top and bottom).
- **Handheld aspect**: Native 3:2 (default), 4:3 or Fill (stretched taller
  to fill the Pocket's screen). The Pocket switches between the two as you
  dock and undock; the change can take a moment after undocking.
- **Display Modes take priority**: with a Pocket Display Mode on (for
  example Backlit Color LCD), the Pocket keeps the original screen shape and
  the aspect settings have no effect. Set Display Mode to off to use them.
- **Fast-forward mode**: the Fast-forward setting now chooses how X works:
  Hold (default), Toggle with X, or Always on. A Fast-forward checkbox that
  was ticked in 0.3.x becomes Always on.
- **Raster effects in fast-forward**: each screen line now keeps the
  scrolling, scaling, window and blending settings the game set for it, so
  perspective and split-screen views such as Final Fantasy IV's world map
  and Final Fantasy I's airship stay correct while fast-forwarding.
- **Turbo button**: hold Y to repeat A or B 15 times a second, in step with
  the game's frames. Choose A, B or Off (default) in the core settings.
- **Remappable**: Fast-forward and Turbo appear in the Pocket's Controls menu,
  so either can be moved to another button.
- **Play Cartridge**: a cartridge that can't be read now shows "Check cart" on
  a red loading bar instead of waiting forever.
- **Smaller core**: EEPROM saves now share the Flash/SRAM save controller,
  the clocks share one timer per clock domain, and the internal-RAM cache
  keeps its tags in compact memory. The freed space keeps room for new
  features. Saves, clocks, playtime and speed behave as before.

After updating, load the core fresh instead of resuming from sleep, so the
new settings menu and the new core match.

Tested with Pokémon FireRed (128 KiB Flash), Golden Sun (64 KiB Flash), Final
Fantasy I & II: Dawn of Souls (SRAM) and The Legend of Zelda: The Minish Cap
(EEPROM) cartridges, a Pokémon ROM with its in-game clock, sleep/wake, the
aspect settings docked and handheld, and fast-forward in the Final Fantasy IV
world map and the Final Fantasy I airship, and Memories saved and loaded on
the final image. Saves, settings, Memories and
sidecars from 0.3.x carry over unchanged.

## 0.3.1 — 2026-11-27

Fix Play Cartridge playtime being lost after sleep/wake. After a wake the
playtime file arrives only once the game has resumed, and 0.3.0 refused it
then, so the next quit saved the time played since waking over the total.
The file is now accepted after the same game and checksum checks, and the
time played since waking is added to it. ROM games are unchanged.

A total already lost under 0.3.0 cannot be recovered by the core; restore an
older `<CODE>-<crc>.gbkstat` from a backup if you have one. Saves, settings,
Memories and sidecars from 0.3.0 carry over unchanged.

## 0.3.0 — 2026-11-27

Play GBA cartridges directly. Insert a Game Boy Advance Game Pak and choose
**Play Cartridge** in the Pocket's file browser: the core reads the game from
the cartridge and plays it with BitBird's features, including Memories,
sleep/wake, fast-forward and the playtime overlays.

- **Any cartridge**: the core reads the header, measures the ROM size and
  detects the save type from the cartridge itself, so it needs no game list.
  ROMs up to 32 MiB are supported.
- **Saves go back to the cartridge automatically** about 10 seconds after the
  game saves, and before you quit. Supported save types: SRAM, 64 KiB Flash
  (Macronix, SST, Panasonic), 128 KiB Flash (Macronix, Sanyo) and EEPROM
  (512 B and 8 KiB).
- **Backups on the SD card**: before the first write of each session, the
  cartridge's save is copied to `Saves/gba/BitBird.GBA/<CODE>-NN.sav` and read
  back. The last eight are kept.
- **Nothing is lost**: if a cartridge can't take a save (an unsupported Flash
  chip, or a contact problem the core detects), the session is saved to
  `Saves/gba/BitBird.GBA/<CODE>-unsaved.sav` instead.
- **Loading screen**: a "Loading..." progress bar is shown while the cartridge
  is copied.

Tested with Pokémon FireRed (128 KiB Flash), Golden Sun (64 KiB Flash), Final
Fantasy I & II: Dawn of Souls (SRAM) and The Legend of Zelda: The Minish Cap
(EEPROM), including Memories in cartridge games.

Fix perspective views drawn on mode-2 BG3, such as the Final Fantasy I
airship: the layer now follows positions the game rewrites every scanline,
as on a GBA, instead of drawing displaced over the scene.

Sound state in Memories is now saved bit-serially, which frees FPGA space;
Memories from 0.2.x still load. Saves, settings, Memories and playtime/RTC
sidecars from 0.2.x carry over unchanged.

## 0.2.1 — 2026-11-20

Fix The Legend of Zelda: The Minish Cap: Link can Roll with R while walking,
and a New Game no longer goes to a black screen after the opening cutscene.

- **BIOS read protection**: code running outside the BIOS now reads the last
  opcode the BIOS fetched, not the BIOS contents, as on a GBA. The Minish Cap
  relies on this to offer Roll.
- **Open bus**: reads of unmapped memory return the most recently fetched
  opcode instead of zero. After its New Game cutscene The Minish Cap reads
  animation data from such an address, and zeros made it loop forever.
- **ARM halfword loads**: LDRH from an odd address returns the aligned
  halfword rotated by 8 bits, and LDRSH from an odd address loads the
  addressed byte sign-extended, as on an ARM7TDMI.

Saves, settings, Memories and playtime/RTC sidecars from 0.2.0 carry over
unchanged.

## 0.2.0 — 2026-11-20

Fix an intermittent black screen at startup, before the BIOS logo. The core's
reset now reaches each internal clock domain through a synchronizer, so every
part of the emulated system leaves reset together; a new build audit checks
that no reset crosses a clock domain without one. Development testing saw this
hang in about 1 of 10 launches before the fix and none in 20+ launches after.

Add **Soft Colors**, an optional mild desaturation in the core menu. It is off
by default, persists, and switches at a frame boundary.

Improve physical link-cable multiplayer: the serial port keeps a fixed cable
clock while the CPU runs fast, handles delayed, missing and noisy peers and
early hand-offs, and the link lines use weak pull-ups. Tested by trading in
Pokémon Emerald between an Analogue Pocket and a Game Boy Advance SP.

Run CPU-heavy scenes faster, which also helps fast-forward, by overlapping
instruction fetches. Fix ARM data-processing instructions that write the PC,
and tag instruction fetches with the correct width. Pause playtime while a
Memory is captured or loaded. Save states store only the defined window-control
bits. Shorten several graphics timing paths for build headroom.

Saves, settings, Memories and playtime/RTC sidecars (`.gbkstat`) carry over
from 0.1.x unchanged.

## 0.1.2 — 2026-11-11

Use **Game Boy Advance** as the shared platform display name (PR #1,
thanks to @davewongillies). Rebuild the full-feature FPGA image with Quartus
Prime Lite 18.1 and verify timing and all 21 physical audits.

## 0.1.1 — 2026-11-09

Fix black screens in Wario Land 4 at save selection and after the level entry
swirl. DMA now waits for palette RAM reads, acknowledges invalid reads from
the BIOS and unmapped range, and writes destinations on transfer completion.
The Pocket smoke test covered gameplay and fast-forward together.

## 0.1.0 — 2026-11-07

Initial public release of GBA by BitBird, based on the hardware-tested candidate.
Includes persistent fast-forward enable/speed/mute settings, adaptive Max pacing,
game saves and RTC, Memories and sleep/wake, and clock/playtime overlays. Adds
the requested Pocket display-mode menu through metadata. Preserves the tested
FPGA image from the accepted playtime candidate. Exported FPGA build inputs
match that qualified candidate byte for byte. The updated standalone checkout
has not been independently recompiled; the November 4 baseline had that separate
rebuild check. See docs/build-validation.md for the current qualification scope.

Source, build/install instructions, credits and licenses accompany the release. Known limitations are documented, including experimental cable
support and incomplete all-game/device coverage. No beta suffix is used.

Playtime uses explicit day/hour/minute units, with decimal digit lookup in
spare block RAM. Day rollover is simulation-covered but was not waited out
on hardware; the user accepted the visible format.
