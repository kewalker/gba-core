# 0.8.1 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source with
fitter seed 7. Minimum setup slack was +0.444 ns and minimum hold slack was
+0.125 ns, using 18,108 ALMs. All 27 physical audits passed, and every clock
crossing is on the reviewed list. The bitstream is the hardware-tested
development candidate. See the
[0.8.1 build receipt](build-validation-0.8.1-receipt.json).

Source change from 0.8.0: a ROM has a clock if it names Nintendo's clock
library, as before, or once it has sent the clock chip a whole command.

Simulation: 249 benches, one of them new for this change, with none lost; 146
public accuracy tests with the same results as 0.8.0; and the start of Pokemon
Radical Red 4.1, which has no library name and read the right date and time.

On Pocket, the final image: Pokemon Radical Red 4.1 had a working clock, also
after sleep and a relaunch, and kept a save and a Memory; an official Pokemon
game's clock and save, and an older Memory, still worked. The dock, the link
cable and reproduction cartridges were not tested.

# 0.8.0 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source with
fitter seed 7. Minimum setup slack was +0.251 ns and minimum hold slack was
+0.125 ns, using 18,100 ALMs. All 27 physical audits passed, and every clock
crossing is on the reviewed list. The bitstream is the hardware-tested
development candidate. See the
[0.8.0 build receipt](build-validation-0.8.0-receipt.json).

Source changes from 0.7.0: the CPU takes instructions from the ROM cache's last
8 bytes in the clock it asks; a DMA's ROM source always steps forward; DMA 1-3
can read the save chip; save writes for reproduction boards that answer BF5B,
BF4B or BF6D, with every 128 KiB Flash chip identified before its save is read;
shorter paths in the sprite cache, display memory and IWRAM read select. Three
of the six seeds tried met timing.

Simulation: 248 benches, and 168 public accuracy tests with none lost against
the previous development build; the whole-machine Memories roundtrip; and
Mother 3, The Minish Cap, Aria of Sorrow, Pokemon Emerald and a Metroid game at
normal speed, with every answer from the kept ROM bytes checked against the ROM.
Reproduction save chips ran on chip models only.

On Pocket, the final image: Pokemon Ruby and Emerald cartridges loaded their
saves and kept a new one across a relaunch; sleep and wake, also during
fast-forward in Golden Sun; older and new Memories; Mother 3 in fast-forward at
Max; and normal play. The dock, the link cable and reproduction cartridges were
not tested.

# 0.7.0 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source with
fitter seed 5. Minimum setup slack was +0.413 ns and minimum hold slack was
+0.069 ns, using 18,003 ALMs. All 27 physical audits passed, and every clock
crossing is on the reviewed list. The bitstream is the hardware-tested
development candidate. See the
[0.7.0 build receipt](build-validation-0.7.0-receipt.json).

Source changes from 0.6.0: register accesses, timers and interrupts run at the
CPU's exact time, with one free-running timer prescaler; a 32 KiB ROM cache
that keeps both halves of a burst; BIOS words return one clock sooner; CPU
fixes for stored PC, base writeback and multiply timing; display register read
masks; a result forwarded while fast-forward ends is kept; Memories accept
every scheduler phase that can be saved; GBA screen colors; an on-screen
warning when a save does not reach the cartridge; Flash commands are withheld
from cartridges that hold SRAM; Atmel Flash page writes; shorter paths in the
CPU and the sprite and text caches. Seeds 7 and 23 also met timing.

Simulation: public GBA test suites on the final source; the whole-machine
Memories roundtrip; every scheduler phase the freeze can save, given to the
production restore check; the CPU with random pauses in IWRAM code; the ROM
and sprite caches against their previous versions with random requests;
fast-forward rates, audio pitch and raster realignment; DMA, link and picture
benches. Atmel Flash writes and the SRAM check ran on chip models only.

On Pocket, the final image: Golden Sun slept and woke during fast-forward; a
Memory made during fast-forward loaded; a cartridge save was kept across a
relaunch; the menu, colors and sound in normal play. The previous candidate,
before the Memories phase fix: a busy Mother 3 scene in fast-forward, older and
new Memories, Golden Sun town exits in fast-forward, and repeated Pokemon Ruby
restarts. The dock and the link cable were not retested.

# 0.6.0 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source with
fitter seed 41. Minimum setup slack was +0.206 ns and minimum hold slack was
+0.085 ns, using 18,236 ALMs. All 27 physical audits passed. The bitstream is
the hardware-tested development candidate. See the
[0.6.0 build receipt](build-validation-0.6.0-receipt.json).

Source changes from 0.5.3: the cartridge clock is read once at launch in Play
Cartridge and set through the emulated clock's own checks; a Memory restore
acknowledges save data without writing it; the VRAM render scheduler takes
the background mode through a synchronizer; the render-clock text and sprite
caches take display control through a two-stage synchronizer; shift-register
recognition is off, so synchronizers stay in fabric registers; DMA, byte-store,
VRAM mirror, OAM DMA and PC+12 accuracy fixes; the link reconnects when the
game sets up the port. Seed 23 also met timing.

Simulation: public GBA test suites (mGBA suite and jsmolka) for the accuracy
fixes; the cartridge clock reader against the emulated S-3511; the save
access and Memories machine benches with restores that keep save data; the
VRAM slot cadence benches with the synchronized mode; Pocket text fetch
benches with the same results before and after the synchronized display
control; 302
physical-cable multiplayer cases. A timing analysis with clock groups and
false paths removed listed every cross-clock path: no synchronizer remains in
a RAM shift register, and render-cache state no longer takes CPU- or
video-clock control directly.

On Pocket, the final image: Golden Sun left towns with fast-forward on
without the black screen; Minish Cap, Metroid Fusion and Mother 3 played; a
cartridge save and a Memory saved and loaded. The candidate before the
clock-crossing fixes: Golden Sun left towns with fast-forward on, and in a
game loaded from the SD card, loading an older Memory and quitting kept the
newer save. Earlier candidates, before the render-scheduler, Memory and
clock-crossing fixes: Pokemon Emerald's clock matched the Pocket's own
cartridge mode across relaunches and its cartridge saved; Pokemon Ruby (dead
clock battery) kept BitBird's clock; cartridge saves in Minish Cap, FireRed
and Golden Sun; Wario Land 4, Final Fantasy I & II, Fire Emblem and Aria of
Sorrow played; Memories, sleep/wake and fast-forward. The link reconnection
after sleep was not tested on hardware.

# 0.5.3 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source with
fitter seed 23. Minimum setup slack was +0.243 ns and minimum hold slack was
+0.009 ns, using 18,195 ALMs. All 27 physical audits passed. The bitstream is
the hardware-tested development candidate. See the
[0.5.3 build receipt](build-validation-0.5.3-receipt.json).

Source changes from 0.5.2, in the cartridge save engine only: the Flash ID
is read as the game library reads it (a wait of about 10 ms in ID mode, then
F0 twice and another wait), and a quit no longer retries a cartridge write
that has failed. Seed 5 missed setup by 0.001 ns with these changes.

Simulation: 77 cartridge benches passed, as on 0.5.2. The save bench gained
a model 128 KiB chip whose ID reads wrong until the wait has passed, as
suspected of Ruby's Sanyo LE26FV10N1TS; 0.5.2's engine refuses it as an
unsupported chip. A new scheduler bench quits after
repeated failed writes; 0.5.2's scheduler holds that quit.

On Pocket, a Pokémon Ruby cartridge whose saves had gone to
`AXVE-unsaved.sav` and whose quit after a save ended with a framework error
saved, quit at once without an error, and showed the new save in the
Pocket's own cartridge mode.

# 0.5.2 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source with
fitter seed 5. Minimum setup slack was +0.208 ns and minimum hold slack was
+0.113 ns, using 18,140 ALMs. All 27 physical audits passed. The bitstream is
the hardware-tested development candidate. See the
[0.5.2 build receipt](build-validation-0.5.2-receipt.json).

Source change from 0.5.1, in the cartridge save backup writer only: the Pocket
answers "created" for a file in a folder that does not exist, and creates
nothing. The writer now opens its index file again without the create flag. If
the file is not there, that session's backups go to `Assets/gba/common/`. The
package also includes the backup folder.

Simulation: 77 cartridge benches passed. The backup ring and launch backup
benches now cover a missing folder, both folders missing, the unsaved-session
file, and a quit right after a save without the folder; the 0.5.1 writer fails
them.

On Pocket, with the backup folder removed, a Golden Sun cartridge was saved and
quit right away without an error, and the backup was in `Assets/gba/common/`.
The Pocket created the normal folder on that quit. The next session had the
save and put its backup in the normal folder.

# 0.5.1 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source with
fitter seed 5. Minimum setup slack was +0.192 ns and minimum hold slack was
+0.069 ns, using 18,178 ALMs. All 27 physical audits passed. The bitstream is
the hardware-tested development candidate. See the
[0.5.1 build receipt](build-validation-0.5.1-receipt.json).

Source changes from 0.5.0: Play Cartridge takes the pre-write save backup in
the background after launch and advances the backup index while the game is
still saving, so a quit or sleep after a save no longer waits for the backup;
a reset waits for the backup writer only when a game save still needs it;
the backup slot accepts 128 KiB files; a store over one of the next two
instructions leaves the already fetched instruction to run, as on the
ARM7TDMI; and a power-of-two cartridge ROM mirrors above its size.

Simulation: the lockstep differential CPU harness against the 0.4.0 CPU
(24 of 24 instruction streams, 5,912,421 instructions; runs end where a
store hits the prefetch window, which the reference does not model) and 45
CPU oracles passed; a 251-bench system sweep matched 0.5.0 except two backup
benches whose older copies lack the new ports, and whose current versions
pass; 77 cartridge benches passed, including new launch-backup and ROM-mirror
benches; and the Memories machine roundtrip and serial CPU state roundtrip
passed.

On Pocket, the final image played Final Fantasy, two Zelda games and Pokémon.
The previous candidate, identical except for the fitter seed, started The
Legend of Zelda (Classic NES Series) from its cartridge. Earlier candidates
quit cleanly right after a FireRed cartridge save, slept and woke after a
background backup, quit right after waking, and left the backup index unchanged
in a session without a save.

# 0.5.0 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source with
fitter seed 41. Minimum setup slack was +0.439 ns and minimum hold slack was
+0.045 ns, using 18,097 ALMs. All 27 physical audits passed. The bitstream is
the hardware-tested development candidate. See the
[0.5.0 build receipt](build-validation-0.5.0-receipt.json).

Source changes from 0.4.0: the execution clock raised from 39.936 MHz to
61.44 MHz, with the CPU rebuilt around a physical register file, a decode
stage and a registered write-back stage, and the bus, DMA, Memories and
scheduler paths registered to meet the faster clock; fast-forward replay of
one per-line palette word and the PR #2 single read per line; the sound mixer at hardware
Direct Sound level with output headroom and a two-stage low-pass before the
48 kHz output; a fix for DMA writes to I/O that landed while the DMA's timing
budget was closed and were written again; sound register reads addressed at
the read address; and the DMA programming latches held in LUT RAM.

Simulation: a lockstep and a retirement-level differential CPU harness
against the 0.4.0 CPU (24 of 24 instruction streams, 5,935,212
instructions) and 45 CPU oracles passed; a 251-bench system sweep matched
the previous candidate on every bench; the audio DMA benches, including the
fast-CPU variants that expose the double write, passed with 0.4.0's counts;
the raster and palette replay, low-pass and audio output benches passed; and
the Memories machine roundtrip and serial CPU state roundtrip passed.

On Pocket, the final image played music and sound effects in Final Fantasy
Tactics Advance and a Pokémon game, ran fast-forward at Max, saved and loaded
a Memory, and saved to a cartridge. The previous candidate, identical except
for sound register reads, played music at normal speed in Final Fantasy
Tactics Advance and other games; ran fast-forward at 2x and Max, including
Final Fantasy I's menus and scrolling; wrote back cartridge saves in FireRed
(128 KiB Flash), Golden Sun (64 KiB Flash), Dawn of Souls (SRAM) and The
Minish Cap (EEPROM); kept an RTC game's clock; saved and loaded a Memory; kept
the playtime total across sleep/wake; and switched the docked aspect settings.

# 0.4.0 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source with
fitter seed 23. Minimum setup slack was +0.287 ns and minimum hold slack was
+0.048 ns, using 17,917 ALMs. All 27 physical audits passed. The rebuilt
bitstream matches the hardware-tested development candidate byte for byte.
See the [0.4.0 build receipt](build-validation-0.4.0-receipt.json).

Source changes from 0.3.1: fast-forward modes and the turbo button; Game Pak
EEPROM through the shared save controller with a new byte-sector engine;
one shared 1/16 s timer per clock domain for the clocks and playtime; the
"Check cart" message; docked and handheld aspect settings (scaler slot
selection, Zoom crop and the Pocket's docked-state notification); a per-line
replay of the display registers during fast-forward; and the IWRAM cache
tags held in two MLAB copies (about 600 ALMs freed, the reason seed 23 now
closes timing with the replay). The new aspect and raster-replay simulations
(both bridge byte orders, crop timing, dock gating, 2x and 1.5x guest rasters
with a negative control) passed. Before these additions, the fast-forward
controls, scheduler, audio and resume simulations, 75 cartridge simulations
(including new EEPROM engine and shared controller scenarios), the 80-test
native cartridge bus set, all 31 compatibility negative controls and the
Memories machine roundtrip passed. The IWRAM tag change keeps identical
behaviour by construction and was checked by elaboration, the fitted build
and the hardware tests below, not by a new simulation.

On Pocket, the development candidates passed cartridge writeback and
pre-write backups in FireRed (128 KiB Flash), Golden Sun (64 KiB Flash), Dawn
of Souls (SRAM) and The Minish Cap (EEPROM); the playtime overlay and its
total across sleep/wake; a Pokémon ROM's in-game clock, including time passed
while the Pocket was off and across sleep/wake; the "Check cart" message with
an empty slot; and the fast-forward toggle and turbo. On the identical final
image, the Docked and Handheld aspect settings switched correctly on dock and
undock (with Display Mode off); fast-forward kept the Final Fantasy IV world
map and the Final Fantasy I airship view, including its horizon, correct;
normal-speed play was unchanged; and a Memory saved and loaded.

# 0.3.1 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source with
fitter seed 13. Minimum setup slack was +0.248 ns and minimum hold slack was
+0.082 ns. All 27 physical audits passed. The rebuilt bitstream matches the
hardware-tested development candidate byte for byte. See the
[0.3.1 build receipt](build-validation-0.3.1-receipt.json).

The only source change from 0.3.0 is the Play Cartridge playtime record. A
new simulation follows a wake: the game resumes, its playtime file arrives
while it plays, the saved total is kept and the time since waking is added,
and a late file for another game is still refused. The 52 cartridge
simulations, the RTC, persistence, overlay and data-table stages, the RTC and
playtime negative controls and the Memories machine roundtrip passed.

On Pocket, Dawn of Souls kept its saved playtime total across sleep/wake on
the identical image. Under 0.3.0 the same test reset the total to the time
played since waking.

# 0.3.0 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source, now
including Play Cartridge, with fitter seed 7. Minimum setup slack was
+0.387 ns and minimum hold slack was +0.078 ns. All 27 physical audits
passed: the 23 release audits plus the Game Pak header, boot-address, save
and EEPROM I/O audits. The rebuilt bitstream matches the hardware-tested
development candidate byte for byte. See the
[0.3.0 build receipt](build-validation-0.3.0-receipt.json).

Development simulation covered the cartridge profile, header, size probe,
save detection, writeback, backup ring and unsaved-session fallback paths
(53 cartridge simulations), the serial Memories sound registers, a state
load that arrives while the cartridge is still being copied, and mode-2 BG3
affine references rewritten every scanline. The graphics, affine, Memories
machine-roundtrip and PPU-resume suites passed with the BG3 change.

On Pocket, the development candidates wrote saves back to Pokémon FireRed
(128 KiB Flash), Golden Sun (64 KiB Flash), Final Fantasy I & II: Dawn of
Souls (SRAM) and The Legend of Zelda: The Minish Cap (EEPROM); Memories
resumed cleanly in cartridge and ROM games; a game kept running after its
cartridge was pulled, and a save made then went to `<CODE>-unsaved.sav` with
the cartridge untouched; and powering off shortly after a save loaded the
previous save without corruption. The final image adds sleep/wake for
cartridge games: Dawn of Souls resumed after waking, then slept and quit again
without errors. On the final image, the Final Fantasy I airship view drew
correctly at normal speed, and the cartridge regression games still worked.

# 0.2.1 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source with
fitter seed 31. Minimum setup slack was +0.590 ns and minimum hold slack was
+0.111 ns. All 23 physical audits passed, including the reset clock-domain
audit. The rebuilt bitstream matches the development candidate byte for byte.
See the [0.2.1 build receipt](build-validation-0.2.1-receipt.json).

Development simulation covered the ARM and Thumb CPU benches, including a new
check of word, halfword and signed loads at every byte offset (104 cases),
five real-BIOS service runs (IRQ wait, division, unpack, header copy and
header validation), and a cartridge that reads the BIOS and unmapped memory
after the real BIOS hands over. That test fails with BIOS read protection
removed.

On Pocket, The Minish Cap got past the New Game opening cutscene, Link rolled
with R while walking, and a previously working game still booted.

# 0.2.0 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source with
fitter seed 31. Minimum setup slack was +0.612 ns and minimum hold slack was
+0.132 ns; recovery and removal checks now cover the reset synchronizers.
All 23 physical audits passed, including the Soft Colors setting crossing and
a reset clock-domain audit that found no reset crossing a clock domain outside
a synchronizer. The rebuilt bitstream matches the hardware-tested 0.2.0
candidate byte for byte. See the [0.2.0 build receipt](build-validation-0.2.0-receipt.json).

Development simulation covered the CPU, graphics, RTC, startup and save-boot,
overlay, serial and save-state stages, the Soft Colors filter and the link
multiplayer peer model. Save-state CPU timing was compared against the same
CPU built without save-state support.

On Pocket, the candidate with the reset fix booted Pokemon Emerald in 20+
launches without the black-screen hang seen in about 1 of 10 launches before.
The release package then linked Pokemon Emerald with a GBA SP in every cable
orientation and start order tested, and passed Emerald launches, a Memory
capture and load, sleep/wake, Soft Colors and fast-forward. The link port
needs cart power, so core.json keeps the cartridge slot powered.

# 0.1.2 full-feature rebuild

Quartus Prime Lite 18.1 compiled the full-feature public FPGA source.
Minimum setup slack was +0.114 ns and minimum hold slack was
+0.089 ns. All 21 physical audits passed.
The rebuilt bitstream matches v0.1.1 byte for byte. Hardware test results below cover the earlier releases.
See the [0.1.2 build receipt](build-validation-0.1.2-receipt.json).

# Wario Land 4 compatibility update

The v0.1.1 image matches the candidate installed and smoke tested on Pocket.
Quartus Lite 18.1 passed setup and hold with margins of +0.114 ns and +0.089 ns.
All 21 physical timing audits passed. Fitter seed 13 uses the existing clock
frequencies and constraints.

The Wario ROM replays checked all 512 palette halfwords at save selection
and nonzero VRAM and palette transfers during room loading. Six focused
simulations covered palette and VRAM ownership, null-source DMA, HBlank
display writes, both audio FIFOs, DMA word reuse, and save-state resume.
Fast-forward controls and return to normal speed also passed simulation.
The Pocket smoke test covered entering and playing a Wario level with
fast-forward. See the [v0.1.1 validation receipt](build-validation-wario-receipt.json).

The public FPGA build inputs match the qualified candidate byte for byte.
The v0.1.1 public checkout did not have a separate standalone rebuild. The checks above
cover the reported Wario failure and the exercised DMA paths.

# Accepted playtime update — November 6, 2026

The shipped image and every exported FPGA build input match the qualified
playtime candidate byte for byte. Its Quartus 18.1 build, all 18 physical
audits and three dedicated timing-cone checks pass. Setup is +0.023 ns,
hold +0.085 ns, with 18,074 ALMs used. Clock frequencies and timing limits
are unchanged. Formatting uses spare block RAM to reduce logic pressure.

The user accepted the visible formatting. Hardware day rollover was explicitly
not tested; day/minute/hour boundaries and the preserved 9999-hour display
limit are covered by independent simulation. Six playtime tests include
2,060 duration vectors, 737,280 paired decimal ROM conversions, 97 complete
pixel frames, accounting and both host byte orders. Run them with
`python scripts/test-playtime.py --run build/playtime-tests-01`.

Image SHA-256:
`96ff681ddfc88d984b2a8a9453411776d69d4cf61a2329a7f4a82932b8c951b5`.

See the [0.1.0 export/qualification receipt](build-validation-receipt.json).
The v0.1.0 standalone checkout did not have a separate recompile. The earlier
November 4 baseline was independently rebuilt byte for byte; its
[historical receipt](build-validation-20261104-receipt.json) is preserved.

Windows tool discovery is tested; Linux remains untested. This is not an
exhaustive game-compatibility claim. Custom color desaturation is not included.
