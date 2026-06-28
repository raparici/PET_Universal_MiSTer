# PET Universal Board for [MiSTer](https://github.com/MiSTer-devel/Main_MiSTer/wiki)

A Commodore PET core for the MiSTer FPGA platform. With the CRTC **on** it is a
**universal board** that runs both the **40-column (4032)** and **80-column (8032)**
models using a real Motorola **6545 CRTC**, exactly like Commodore's late "universal" /
Fat-40 board. With the CRTC **off** it becomes a genuine **pre-CRTC PET** (40-column,
fixed video timing, original non-CRTC editor ROM) for software that is incompatible with
the CRTC machines.

It therefore **encapsulates the older PET2001** machine as a single OSD switch, so one
core covers the whole family. It is **derived from**
[PET2001_MiSTer](https://github.com/MiSTer-devel/PET2001_MiSTer) (the MiSTer port), which
in turn is a port of Thomas Skibo's Pet2001 FPGA design. See **Credits** below.

## Features

- **Video mode** (OSD) — one selector picks the machine:
  - **PET2001 / 3032 (no CRTC)** — pre-CRTC PET: fixed 40-column video timing and the
    original non-CRTC editor ROM, for software that does not run on the CRTC machines.
  - **Fat 4032 (CRTC)** — universal board, 40 columns.
  - **8032 (CRTC)** — universal board, 80 columns.

  Changing mode resets the core so the firmware re-initialises for the new machine.
- **Refresh rate** (OSD) — **50 Hz** (PAL) or **60 Hz** (NTSC). The CRTC models load the
  matching editor ROM (the editor programs the CRTC timing); the pre-CRTC model switches
  its fixed raster. So all three models run at the chosen rate.
- Real **6545 CRTC** (UM6845R) video timing driving a separate video RAM
  (1 KB mirrored in 40 col, 2 KB linear / even-odd in 80 col).
- **CPU speed**: Normal / x2 / x4 / x8 (drives keep working at any speed).
- **IEEE-488 drives** with `.d80` / `.d82` (8050 / 8250) and `.d64` (4040) image
  mounting; single- vs double-sided is detected from the image.
- **64 KB RAM expansion** (OSD) — 8096-style internal expansion via the `$FFF0`
  banking register, for software such as LOS-96.
- **Character set** (OSD) — *Auto* (the software graphics/text switch, `POKE 59468`),
  or force *Symbolic* (graphics) / *Business* (text, lower-case).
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
- **`Video`** (OSD) selects the machine — **2001/3032 (no CRTC)**, **Fat 4032
  (CRTC, 40 col)** or **8032 (CRTC, 80 col)**; the core resets so the firmware
  re-initialises for the chosen mode.
- **`Refresh Rate`** (OSD) selects **50Hz** or **60Hz** for the chosen model; the core
  resets so the matching editor ROM (CRTC models) or fixed raster (pre-CRTC) takes effect.

## System ROM

The default system ROM (BASIC 4.0 + editors + kernal + character ROM) is built into
the bitstream. The combined image carries five editor copies — the pre-CRTC editor and
the 40- and 80-column CRTC editors, each in 50 Hz and 60 Hz variants — and the core
selects the right one from the `Video` and `Refresh Rate` switches at runtime.

A custom system ROM can be loaded from the OSD (`Load System ROM`). It must match the
built-in combined image layout (the five editor copies plus BASIC 4.0, character ROM and
kernal at the same offsets). A stock single-editor dump only works in its own mode.

## Credits

- **PET Universal Board core** — Copyright (C) 2026 **Ruben Aparicio**.
- Based on **PET2001_MiSTer** — MiSTer port Copyright (C) 2017-2019 **Sorgelig**.
- Original **Pet2001** FPGA core by **Thomas Skibo** (`Pet2001_Nexys3`).
- **6545 CRTC**: `UM6845R` Copyright (C) 2018 **Sorgelig** (from Amstrad_MiSTer).

## License

GPL v2. Each source file carries its own license header. Thomas Skibo's original
modules keep their BSD-style notices (GPL-compatible); the combined work is
distributed under the GNU General Public License v2.
