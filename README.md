# Metroid: Zero Lag

*NES · Metroid (USA) · stock 128K MMC1 cartridge · version 1.1*

<p align="center">
<img src="images/title.png" width="512" alt="The patched title screen: the Metroid logo with ZERO LAG under it, PUSH START BUTTON, and PATCH 1.1 beside the 1986 Nintendo copyright.">
</p>

Metroid: Zero Lag is a patch that removes the slowdown from Metroid for the NES. The original slows down when many enemies are on screen and stalls each time Samus enters a new room. The patched game runs on the original cartridge hardware, the same MMC1 board and 128K of program ROM. Gameplay is identical to the original, [verified by comparing memory after every game step](#equivalence-with-the-original).

| Lag frames in 5.3 hours of recorded play | Original | 1.0 | 1.1 |
|---|---:|---:|---:|
| Brinstar | 12,278 | 1,495 | **0** |
| Norfair | 5,821 | 492 | **0** |
| Kraid's lair | 2,054 | 295 | **0** |
| Tourian | 8,033 | 252 | **0** |
| Ridley's hideout | 4,961 | 316 | **0** |
| **Total** | **33,147** | **2,850** | **0** |

A lag frame is a video frame that starts before the game has finished its work for the previous one. The screen isn't updated and the game falls one frame behind. [How it's measured](docs/how-it-works.md#measurement).

Version 1.0 removed the slowdown during play. Its remaining lag frames are almost all single frames at room entries, about one per room, where the original drops two or three. These recordings enter more than 2,900 rooms. Version 1.1 removes those frames by drawing each room before Samus enters it.

## Playing it

You need your own copy of Metroid (USA) for the NES. The patch contains none of the game; it changes your copy.

1. Download the patch for your copy from the [latest release](https://github.com/jslepicka/metroid-zero-lag/releases/latest):
   - **iNES header**, for copies with the original header, including No-Intro's `Metroid (USA).nes` and GoodNES's `Metroid (U) (PRG0) [!].nes`
   - **NES 2.0 header**, for copies with the newer header

   The game is the same in both. If you're not sure which you have, try the first; the patcher will refuse the wrong one.
2. Apply it to your `.nes` file with a BPS patcher: [Rom Patcher JS](https://www.marcrobledo.com/RomPatcher.js/) works in a browser, or [Flips](https://github.com/Alcaro/Flips) on your computer.
3. Play the patched ROM in an NES emulator, or copy it to a flash cartridge. It uses the same MMC1 board as the original. Users have reported that the patched game runs on real hardware. The tests described below were run in emulators.

You'll know it worked when the title screen says **ZERO LAG**, with **PATCH 1.1** beside the copyright.

**Updating from 1.0?** Patch your original copy of the game, not the 1.0 ROM.

<details>
<summary>File and ROM hashes</summary>

File hashes cover the whole `.nes` file; ROM hashes leave out the 16-byte header, so they're the same for both headers.

| Before patching | CRC32 | SHA-1 |
|---|---|---|
| File, iNES header | `A2C89CB9` | `ecf39ec5a33e6a6f832f03e8ffc61c5d53f4f90b` |
| File, NES 2.0 header | `D1A02CAB` | `2080059bea4563ffff7535e6c0a0f3bc2f34b194` |
| ROM | `70080810` | `fdbfc7871962f72a1ef57e5a7e456164fb93430b` |

| After patching (1.1) | CRC32 | SHA-1 |
|---|---|---|
| File, iNES header | `FDCC3388` | `6b2c53ff75b0b38a0cb4b8f43aeeced56f95265f` |
| File, NES 2.0 header | `8EA4839A` | `4abd493f337ead73b7d1a5c9c74c5f95cdad2e0a` |
| ROM | `2F0CA721` | `c36780cf366f2691a70f5be9160de7c6ec7837a5` |

</details>

## Equivalence with the original

The patch changes how long the game's code takes to run, not its results. Enemy movement, collisions, damage, item drops, random numbers and the original's bugs are unchanged.

To test this, the original and the patched ROM run with the same controller input at every game step (one pass through the main loop). After each step, CPU RAM and cartridge work RAM are compared. They hold the position, state and health of every object, the random number state, the room layouts and the items collected. The displayed frame is also compared pixel by pixel.

| Compared with the original | |
|---|---|
| Game steps compared | **4.0 million**: 5.3 hours of recorded play and about 19 hours of bots and random buttons, with deaths and resets |
| Steps with a gameplay difference | **0** |
| Map coverage | Every room Samus can enter |

Optimized checks return early only when the result is guaranteed to match the original. All other cases run the original code.

The method, the memory excluded from the comparison and the known differences are in [Equivalence testing](docs/how-it-works.md#equivalence-testing).

## Main optimizations

**[How it works](docs/how-it-works.md)** covers each of these in detail, with the original and new code.

**[Predictive room drawing](docs/how-it-works.md#predictive-room-drawing).** The original draws each room on entry, which takes about 52,000 cycles, or 1.7 frames. The patched game predicts the next room from Samus's position and movement and draws it into a spare buffer, using the idle time at the end of each frame. The vertical-blank interrupt can suspend the drawing at any instruction. In 5.3 hours of recorded play, 2,905 of 2,919 rooms were complete on entry. The other 14 were the first rooms loaded at a start, continue or elevator arrival, and caused no lag frames.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/13-pre-draw-dark.svg">
  <img src="images/13-pre-draw-light.svg" alt="The game finishes its step and starts drawing the next room. The next interrupt pauses the drawing, and it resumes after the following game step. When Samus enters the room, the game switches to the finished buffer." width="100%">
</picture>

**[Run-length encoded graphics](docs/how-it-works.md#1-compressed-graphics).** The original ROM has almost no free space, and its tile graphics are stored uncompressed. The build run-length encodes 21,090 bytes of them, which frees about 4,200 bytes for new code. The decoder is 83 bytes.

**[Faster per-frame routines](docs/how-it-works.md#where-the-time-went).** Game steps that exceeded one frame in the original now take 39% fewer cycles on average:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/02-busy-frame-cycles-dark.svg">
  <img src="images/02-busy-frame-cycles-light.svg" alt="Stacked bars. Original: 32,432 cycles, more than one frame of 29,780.5. Now: 19,726 cycles, less than one frame." width="100%">
</picture>

- **[Music](docs/how-it-works.md#the-music-engine-ten-times-a-frame):** the sound engine skips channels with no pending request, which saves about 2,500 cycles in every frame.
- **[Sprites](docs/how-it-works.md#drawing-sprites-with-one-index):** the placement tables are rearranged so one index register reads all of a sprite's data. Each sprite takes 63 cycles instead of 164.
- **[Collisions](docs/how-it-works.md#collision-checks-that-reject-early):** an early-out test rejects pairs of objects that are too far apart before the full test runs.
- **[Area-specific code](docs/how-it-works.md#area-specific-code):** Tourian, Kraid's lair and Ridley's hideout have their own versions of the enemy movement and drawing routines.

## More

- **[How it works](docs/how-it-works.md):** profiling, the rewritten routines, ROM and RAM use, and equivalence testing
- **[Changelog](CHANGELOG.md):** what changed in each version
- **[Building from source](docs/how-it-works.md#building-from-source):** needs Python 3 and your own copy of the game

To report slowdown or a difference from the original, [open an issue](https://github.com/jslepicka/metroid-zero-lag/issues) and include the room.
