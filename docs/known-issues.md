# Known limitations — 0.8.0

- Compatibility is supported by the reported hardware tests and development
  regressions, not an exhaustive all-games claim. CPU, video, audio and unusual
  save-device edge cases remain possible.
- Fast-forward speed depends on workload. Max uses adaptive pacing and is not
  a fixed multiplier; its ceiling is about 3.7x, and busy scenes run slower.
  In CPU-saturated scenes the fixed 1.5x and 2x speeds can show little gain,
  because the game drops to every other frame; Max adapts instead.
- During fast-forward the Pocket shows each screen line from whichever game
  frame drew it last. Per-line register effects (perspective, split screens,
  scrolling waves) and a one-entry palette gradient stay aligned, but sprites
  and background graphics that change every frame can show thin seams or
  scan lines, for example around a walking character or across a menu that
  redraws itself each frame. Effects that rewrite several palette entries or
  sprites every scanline, or switch the video mode partway down the screen,
  can still band. Normal speed is not affected.
- The TV screen and Handheld screen shapes have no effect while a Pocket Display
  Mode is on. After undocking, the handheld shape can take a moment to apply.
- Save states and sleep/wake have positive user test reports. Cross-core and
  cross-identity Memories are unverified. Preserve normal game saves.
- Cartridge RTC has positive reports, but rare cartridge peripherals and all
  calendar/offline edge cases have not been exhaustively checked.
- Pocket display-mode availability depends on firmware. The added menu was
  reported working; every effect's visual behavior, blending control and
  sleep/power persistence has not been separately established.
- Dock support is enabled in metadata. Broad controller/peripheral acceptance
  is not established by the handheld tests.
- The portable build has been tested on Windows with Quartus Lite 18.1. Linux
  builds and a complete portable functional regression suite remain unverified.
- Play Cartridge: a cartridge's clock is
  read once at launch and never written, so a clock change made in the game
  lasts only while BitBird keeps it and does not reach the cartridge.
- Play Cartridge depends on clean cartridge contacts. Dirty contacts can stop
  a cartridge starting, make a save read wrongly or make a write fail (the
  save then goes to `<CODE>-unsaved.sav`); clean them before reporting a bug.
- Play Cartridge can write the save chips of some reproduction cartridges (chip
  IDs BF5B, BF4B and BF6D). This passed simulation but has not been tried on a
  real cartridge.
- Loading a Memory keeps the game's current save. A save made in the game
  after loading an older Memory replaces the newer one.
- The link cable's reconnection after sleep or a Memory load passed
  simulation but has not been tested on hardware.

See [validation](https://github.com/kewalker/gba-core/blob/main/docs/build-validation.md) for the build, simulation and hardware test scope.
