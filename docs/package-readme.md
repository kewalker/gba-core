# GBA by BitBird — 0.8.1

Game Boy Advance compatible openFPGA core for Analogue Pocket. Plays GBA
cartridges directly (Play Cartridge), with saves written back to the cart,
as well as ROMs from the SD card.

Merge the supplied Cores, Platforms, Assets and Saves folders into your Pocket card.
Back up first, and merge the folders: replacing `Saves` would delete your saves.
On a Mac, choose Merge, not Replace.
Place your own 16 KiB BIOS at Assets/gba/common/gba_bios.bin and uncompressed
GBA games under Assets/gba/common. BIOS, games and saves are not included.

See [installation and controls](installation.md), [known limitations](known-issues.md). Core identity is BitBird.GBA; logo EZ.
Pocket OS 2.0+ is needed for the advertised LCD/CRT display-mode features.

Press X to turn fast-forward on or off, or set it to Hold or Always on in the
core settings, where speed and optional mute are chosen too. Turbo repeats A or B
while Y is held. Use the Pocket's Controls menu to move either button.
TV screen and Handheld screen set the picture shape for the TV and the
Pocket's screen; they apply with Display Mode off. Use the game's normal saves and keep backups;
Pocket Memories and sleep/wake serve a different purpose.

[LICENSE](LICENSE) contains GPL version 3. It applies to project-authored material
as described in [license scope](LICENSE-SCOPE.md). Analogue and Intel/Altera
files retain their existing terms; see [credits/notices](THIRD_PARTY_NOTICES.md).
See [SOURCE.md](SOURCE.md) for the matching source commit and companion archive.
The package is provided without warranty.
