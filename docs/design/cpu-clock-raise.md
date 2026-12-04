# CPU clock raise: design note

Status: design. Branch `feature/ff-cpu-speed`. Goal: run the execution
domain (CPU, bus, memory map, DMA, timers, APU) at 66.56 MHz (PLL VCO
798.72 MHz / 12), later 79.872 MHz (/10), instead of 39.936 MHz (/20).
Fast-forward Max then ticks guest time up to ~4.0x (~4.8x) native instead of
2.38x, and CPU-bound scenes speed up by the same factor provided clocks per
instruction (CPI) do not rise.

## Measured starting point

Timing census: the 0.4.0 source fitted with only the PLL output changed
(`build/cpu-census-66`, then `-66b` after step 1). At 66.56 MHz (15.02 ns):

| Source -> destination | Endpoints | Worst |
|---|---:|---:|
| CPU -> CPU (register file r -> r: 1,594 paths) | 1,469 | -8.56 ns |
| CPU -> cycle scheduler / prefetch model | 69 | -8.23 ns |
| DMA -> memory map, serial, APU, OAM, IWRAM, Memories | ~1,600 | -7.73 ns |
| Memories engine -> APU, RTC, CPU, DMA, timers, VRAM scheduler | ~1,700 | -7.17 ns |
| CPU -> memory map, APU, RTC, DMA, VRAM scheduler, saves | ~1,800 | -6.89 ns |
| APU -> audio output | 20 | -6.69 ns |

At 39.936 MHz the same design has +1.4 ns slack, so every one of these is a
path that just fits in 25 ns today. Step 1 (done, commit 5e365a3) moved the
Memories register address behind a settled two-clock window; it removed one
source but most endpoints are reached from several sources.

## The two single-clock chains

1. **CPU commit chain.** The worst path, 23.3 ns of data delay: PC r[15] ->
   Thumb decode -> overlap decision (bus_valid) -> memory map IWRAM cache hit
   -> back into the CPU -> mode/bank selection (bank_restore_mode,
   high_switch_fiq) -> register-file write enable and data mux -> r[14]. The
   core is a multi-cycle state machine with an IWRAM overlap shortcut: one
   clock decodes, reads registers, shifts, adds, sets flags, resolves banking
   and writes the flip-flop register file, and that clock also waits on the
   bus response.

2. **Bus access chain.** Requester state (CPU or DMA) -> address -> memory
   map decode (hit_*) -> peripheral ready/read data -> back to the requester,
   in one clock. Writes complete combinationally in the request clock.

## Constraint: keep CPI

Pipelining everything by one clock is not a win: 2 x 15.02 ns = 30 ns is
slower than today's 25 ns single-clock access. The design keeps the hot
cases at one clock per instruction / per access and pipelines only the
rest.

### Bus classification

Stays one clock (made short, not pipelined):
- IWRAM cache hit for CPU reads and instruction delivery from IWRAM.
- Writes that only update a local register file entry.

Gains a request register (one more clock; these already take several):
- I/O register reads and writes (memory map decode, peripherals).
- Palette, VRAM, OAM, BIOS, IWRAM miss.
- Cartridge (ROM/save) and external EWRAM requests.
- DMA address decode and ready (DMA already spends 2+ clocks per unit).
- Memories register access (two-clock window, step 1).

All masters already wait on ready/valid (CPU `bus_ready`, DMA
`dma_ready_signal`, Memories `register_valid`), so an extra clock fits the
protocol. Guest timing is unaffected: the cycle scheduler charges guest
cycles separately from physical clocks.

### CPU pipeline

Convert the core to the ARM7TDMI's own three stages plus a registered
write-back:

| Stage | Work |
|---|---|
| Fetch | issue PC to the bus; IWRAM hit data returns the next clock |
| Decode | decode, register-file read, operand select, shift amount |
| Execute | barrel shift, ALU, flags, branch target, load/store address |
| Write-back | bank selection and register-file / CPSR write |

- Forwarding from execute and write-back results into decode operands keeps
  dependent ALU instructions back to back.
- Branches, exceptions, mode switches, loads to PC and multi-cycle classes
  (LDM/STM, multiply, SWP) flush or stall exactly as today's state machine
  sequences them; their guest cycle charges do not change.
- The cycle accounting (CPU -> scheduler -> prefetch model) moves one
  stage later: the cost is computed from registered decode results, and the
  scheduler's lookahead bound already tolerates a one-clock delay in
  charge arrival (it includes pending charges).

## Clock-dependent constants

Change together with the PLL: scheduler TICK_NUMERATOR/DENOMINATOR
(16.777216/66.56 = 2048/8125), RTC CLOCK_HZ, EEPROM PROGRAM_CYCLES, serial
fixed cable phase, playtime/audio pacing that counts CPU clocks, timing
audit scripts with CPU-clock bounds.

## Verification

- CPU: dev repo CPU regression and the differential trace against the
  current core (immediate and delayed responses, self-modifying code), with
  cycle-charge equality per instruction.
- Bus/DMA/cartridge/Memories: dev repo bus, DMA, 75 cartridge simulations,
  native bus set, real-machine Memories roundtrip (byte-identical image).
- Census at 66.56 MHz after every step; fit and the 27 audits at the target
  clock; seed sweep.
- Hardware: normal speed regression, fast-forward in CPU-bound scenes (Final
  Fantasy I airship), Memories, saves, link cable.

## Order

1. Memories register address two-clock window (done).
2. Bus: request register for slow targets; DMA decode register.
3. CPU: registered write-back with forwarding (removes the bank/write-enable
   tail from the commit chain).
4. CPU: decode/execute split with forwarding; registered fetch response.
5. Cycle accounting one stage later.
6. Constants, PLL, census, seeds, hardware.

Each step is functionally neutral at 39.936 MHz and is verified there before
the clock changes.

## Revision after step 3 (December 3)

Registered write-back over the flip-flop register file (step 3) was
reverted: forwarding muxes at the head of every read lengthened the
execute chain (66.56 MHz census -9.24 ns vs -8.15 ns) and the design no
longer fitted at 39.936 MHz (18,320 ALMs). Incremental pipelining of the
current core does not work on this nearly full device.

Proven for the redesign: an instruction is never pending
(`exec_pending`) during a data, block or swap cycle, in the 45 legacy
oracles and in timed mode (IWRAM loop with overlap, DMA benches,
real-machine Memories run). The execute branch can be selected from
registered state, without `bus_ready` in the same clock.

### CPU core rewrite, milestone 1: physical register file

- All 31 ARM general registers (R0-R7, R8-R12 user/FIQ, R13/R14 for User,
  FIQ, IRQ, SVC, ABT, UND) in LUT-RAM, addressed by (mode, register).
  Mode switches change the mapping only: no bank save/restore/swap logic.
- Read ports follow the existing production ports, whose indices are
  already registered at fetch (`fetched_read_indices`): Rn, Rs, Rd, the
  fetch-time Rm, plus SP and LR. One LUT-RAM copy per port; PC stays a
  register.
- Write ports: main and aux (written to every copy). Exception link and
  SP/LR writes become main/aux writes at the mapped address.
- Memories image unchanged: state capture/restore reads and writes the
  same register words through the mapping.
- Verification: 45 oracles, IWRAM loop clocks, DMA benches, byte-identical
  Memories capture, and a 39.936 MHz fit check before any census.

### Milestone 1 detail: register file module and integration

Physical index (5 bits): 0-7 R0-R7; 8-12 R8-R12 user/system; 13-17
R8-R12 FIQ; 18/19 R13/R14 user/system; 20/21 FIQ; 22/23 IRQ; 24/25 SVC;
26/27 ABT; 28/29 UND. `phys(mode, reg)`; an invalid mode maps as user,
matching today's default bank branch. PC stays a flip-flop register.

Module `gba_cpu_regfile`: N combinational read ports, two write ports
(main, aux; aux wins on the same index, as today). Live-value table:
bank A (main) and bank B (aux) LUT-RAMs, one copy per read port each,
and a 30-bit table of which bank last wrote each index. Reads select by
the table.

Banking operations become ordinary physical writes, addressed with the
mode in force during the instruction's clock:
- save_bank(sp, lr): writes only when the value differs from the slot
  (exception return with SP writeback); otherwise no-op.
- restore_bank / switch_high_regs: no-ops (the mapping follows CPSR).
- Exception entry link (IRQ, SWI, UND): write phys(new mode, 14).
- write_high_shadow(bank, i, v): write phys(bank, 8+i).
- write_user_register / block_user_value: user-mode mapping.

Memories: words 0-15 are the current-mode view; 18-33 banked SP/LR and
35-44 the inactive high bank are read and written at their physical
slots. Restoring the current mode's slots from words 13/14 takes
precedence, so old images load unchanged; a new capture differs from
0.4.0 only in the current mode's stale bank words (and the image
checksum). Serial rings for banked SP/LR shift by read-modify-write.

### Milestone 1 result (December 3)

Integrated in `arm7tdmi_core.sv` (the standalone `gba_cpu_regfile` module
stays as the tested model; the arrays are written inside the CPU's clocked
block, where the write intents are known).

- Area: 17,073 ALMs at 39.936 MHz (0.4.0: 17,917), all twelve register-file
  arrays inferred as MLAB.
- Registered bank code `rf_bank` (updated with the CPSR mode bits) instead of
  a mode decode on every read.
- Per-logical live-value bits `logical_live` / `logical_aux` are registered
  from the next bank code and next table, so a read port is a 15:1 bit select
  by its index plus the MLAB read. The fetch-time Rm read (late index from
  the IWRAM hit) depends on this.
- Debug register outputs read a view that only diagnostic and simulation
  builds compile: Quartus infers RAM before removing unused outputs, so extra
  read addresses would turn a copy into flip-flops.
- Timing at 39.936 MHz: -0.15 to -0.55 ns (fitter variation) on one path,
  Rs read -> long multiply-accumulate -> register-file write data (MLAB
  data-in setup). Milestone 2 registers the operands before execute, which
  removes the read from this path.

Verification:
- Lockstep differential against 0.4.0 with its System->User MSR fix: 24
  configurations (12 seeds, timed and untimed), 200 runs x 5,000 clocks
  each, every mode, ARM and Thumb.
- 45 historical oracles with their register pokes and peeks rewritten for the
  physical file (sim-only `sim_poke*`, `sim_set_cpsr`, `rf_view`, `sim_bank`).
- IWRAM loop 1,863 clocks (0.4.0: 1,863), VRAM/audio/word-reuse DMA benches.
- Memories machine roundtrip: capture byte-identical to 0.4.0.

0.4.0 defect found by the differential: MSR from System to User mode loses
R13/R14 (bank save and restore hit the same User/System storage in one
clock). The new core keeps them, as the architecture requires.

66.56 MHz census after milestone 1 (`build/cpu-census-66g`): worst -10.52 ns,
10,136 endpoints (before: -8.15, 8,412). Worst path: bank code -> Rs read
address -> MLAB read (~6 ns) -> multiply (4.9 ns) -> 64-bit accumulate
(~2.9 ns) -> N/Z/C/V -> CPSR (~7.4 ns). The MLAB read is slower than the
flip-flop mux it replaced, which is why the census is worse; milestone 2
moves the read out of execute. Even from registered operands, multiply,
accumulate and flags exceed 15 ns, so long multiplies need two physical
clocks (their guest cycle charges are unchanged).
