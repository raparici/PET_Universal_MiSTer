# PET Universal Board for [MiSTer](https://github.com/MiSTer-devel/Main_MiSTer/wiki)

A Commodore PET **universal board** core for the MiSTer FPGA platform: a single board
that runs both the **40-column (4032)** and **80-column (8032)** models using a real
Motorola **6545 CRTC**, exactly like Commodore's late "universal" / Fat-40 board.

This is a **separate, standalone core**. It does **not** replace the existing
[PET2001](https://github.com/MiSTer-devel/PET2001_MiSTer) core: the machines differ
(CRTC vs. fixed timing, 40 vs. 80 columns) and some software runs only on one of them.

It is **derived from** PET2001_MiSTer (the MiSTer port) which in turn is a port of
Thomas Skibo's Pet2001 FPGA design. See **Credits** below.

## Features

- **40 / 80 columns**, switchable from the OSD (`Columns`). A column change selects the
  matching editor ROM and resets the core so the firmware reprograms the CRTC.
- Real **6545 CRTC** (UM6845R) video timing driving a separate video RAM
  (1 KB mirrored in 40 col, 2 KB linear / even-odd in 80 col).
- **CPU speed**: Normal / x2 / x4 / x8.
- **IEEE-488 drives** (4040 / 8250) with disk image mounting.
- **Tape** (`.TAP`) via virtual cassette, and direct **`.PRG`** injection into RAM.
- Screen color **white / green**, scandoubler / HQ2x / CRT scanline filters,
  aspect-ratio and scaling options.

## Installation

Copy the `.rbf` to your MiSTer SD card. Put your programs (`*.prg`, `*.tap`) and disk
images in the **`PET_Universal`** folder.

### Usage

- **F12** opens the OSD.
- **`.PRG`** files are injected straight into RAM — no `LOAD` needed.
- **`.TAP`** files use the virtual tape: press **F1** to issue `LOAD`, then select the
  `.TAP` in the OSD.
- **`Columns`** (OSD) switches between 40 and 80 columns; the machine resets so the
  matching editor ROM reprograms the CRTC.

## System ROM

The default system ROM (BASIC 4.0 + editors + kernal + character ROM) is built into
the bitstream. The combined image carries both the 40- and 80-column editors so the
`Columns` switch can select the right one at runtime.

A custom system ROM can be loaded from the OSD (`Load System ROM`). To support both
column modes a custom image must include both editors (40-col at the standard `$E000`
offset and the 80-col editor one address line apart); a stock single-editor dump only
works in its own mode.

## Credits

- **PET Universal Board core** — Copyright (C) 2026 **Ruben Aparicio**.
- Based on **PET2001_MiSTer** — MiSTer port Copyright (C) 2017-2019 **Sorgelig**.
- Original **Pet2001** FPGA core by **Thomas Skibo** (`Pet2001_Nexys3`).
- **6545 CRTC**: `UM6845R` Copyright (C) 2018 **Sorgelig** (from Amstrad_MiSTer).

## License

GPL v2. Each source file carries its own license header. Thomas Skibo's original
modules keep their BSD-style notices (GPL-compatible); the combined work is
distributed under the GNU General Public License v2.
