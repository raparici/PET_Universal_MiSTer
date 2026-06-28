`timescale 1ns / 1ps
///////////////////////////////////////////////////////////////////////////////
//
// Initial Engineer (2001 Model):          Thomas Skibo
// Brought to 3032 and 4032 (non CRTC):    Ruben Aparicio
// 
// Create Date:      Sep 23, 2011
//
// Module Name:      petuniversal_hw
//
// Description:      Encapsulate all Pet hardware except cpu.
//
//////////////////////////////////////////////////////////////////////////////
//////////////////////////////////////////////////////////////////////////////
//
// Copyright (C) 2011, Thomas Skibo.  All rights reserved.
// Copyright (C) 2019, Ruben Aparicio.  All rights reserved.
// 
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions are met:
// * Redistributions of source code must retain the above copyright
//   notice, this list of conditions and the following disclaimer.
// * Redistributions in binary form must reproduce the above copyright
//   notice, this list of conditions and the following disclaimer in the
//   documentation and/or other materials provided with the distribution.
// * The names of contributors may not be used to endorse or promote products
//   derived from this software without specific prior written permission.
// 
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
// AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
// IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
// ARE DISCLAIMED. IN NO EVENT SHALL Thomas Skibo OR CONTRIBUTORS BE LIABLE FOR
// ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
// DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
// SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
// CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
// LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY
// OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF
// SUCH DAMAGE.
//
//////////////////////////////////////////////////////////////////////////////

module petuniversal_hw
(
	input [15:0]     addr, // CPU Interface
	input [7:0]      data_in,
	output reg [7:0] data_out,
	input            we,
	output           irq,

	output           pix,
	output           de,          // active display enable (aligned with pix)
	output           HSync,
	output           VSync,
	output           HBlank,
	output           VBlank,

	output [3:0]     keyrow, // Keyboard
	input  [7:0]     keyin,

	output           cass_motor_n, // Cassette
	output           cass_write,
	input            cass_sense_n,
	input            cass_read,
	output           audio, // CB2 audio

   input  st_ieee_bus ieee_i,
   output st_ieee_bus ieee_o,

	input  [15:0]    dma_addr, // 1 line added so to support 32KB RAM PRG Injection
	input   [7:0]    dma_din,
	output  [7:0]    dma_dout,
	input            dma_we,
	
	input            clk_speed,
	input            clk_stop,
	input            diag_l,
	input            mode80,     // 0 = 40 col (1 KB + mirror), 1 = 80 col (2 KB linear)
	input            crtc_off,    // 1 = bypass CRTC, fixed-timing 40-col video (pre-CRTC PET)
	input            refresh60,   // 0 = 50 Hz, 1 = 60 Hz (selects the CRTC editor ROM / fixed raster)
	input            exp_en,      // 1 = 64 KB RAM expansion present (8096-style $FFF0 banking)
	input      [1:0] charset_sel, // charset half: 0 = Auto (VIA CA2), 1 = Symbolic, 2 = Business
	input            clk,
	input            ce_7mp,
	input            ce_7mn,
	input            ce_cpu,      // CPU/Phi2 enable (PIA/VIA), scales with turbo
	input            ce_1m,       // CRTC CCLK (1 MHz, fixed)
	input            ce_dot,      // pixel/dot-clock enable (8 MHz 40 col / 16 MHz 80 col)
	input            ce_vidp,     // fixed-video dot-clock phase 0 (~7 MHz, crtc_off path)
	input            ce_vidn,     // fixed-video dot-clock phase 1 (~7 MHz, crtc_off path)
	input            reset
);

/////////////////////////////////////////////////////////////
// Pet ROMS incuding character ROM.  Character data is read
// out second port.  This brings total ROM to 16K which is
// easy to arrange.
/////////////////////////////////////////////////////////////
wire [7:0]	rom_data;

// Char ROM address: CRTC video path or fixed-timing path, selected by crtc_off.
wire [10:0] charaddr_crtc;
wire [10:0] charaddr_fixed;
wire [10:0] charaddr_raw = crtc_off ? charaddr_fixed : charaddr_crtc;

// Charset half (charrom A10): 0 = Symbolic (graphics), 1 = Business (text/lower-case);
// characters-2 holds both halves.  Selected here for both video paths from VIA CA2 so the
// software graphics/text switch (POKE 59468) works in CRTC and fixed modes alike.  The OSD
// overrides it: Auto = VIA CA2, Symbolic/Business force the half for software that doesn't
// set the mode itself.
wire	video_gfx;	// VIA CA2 graphics/lower-case select (driven by io, below)
wire charset_half = (charset_sel == 2'd1) ? 1'b0          // force Symbolic
                  : (charset_sel == 2'd2) ? 1'b1          // force Business
                  :                          video_gfx;   // Auto: VIA CA2 graphics/text
wire [10:0] charaddr = {charset_half, charaddr_raw[9:0]};
wire [7:0] 	chardata;

wire rom_wr = dma_we & dma_addr[15];

// CPU $E000-$E7FF = screen editor.  the system ROM holds five editor copies; the window
// is remapped to the matching one per Video (crtc_off/mode80) + Refresh Rate (refresh60).
// ed_base = ROM offset >> 11 (all copies are 2 KB aligned).  The CRTC editors program the
// CRTC timing, so 50/60 Hz pick different ROMs; the pre-CRTC editor is refresh-independent
// (its refresh is set by the fixed video generator).  $0000/$0800 are in the video RAM
// region, free as ROM.
wire        editor_sel = (addr[15:11] == 5'b1110_0);   // $E000-$E7FF
wire [3:0]  ed_base =
	crtc_off ? 4'b0000 :                            // pre-CRTC editor   @ $0000
	mode80   ? (refresh60 ? 4'b0101 : 4'b0100) :    // 80-col: 60Hz @ $2800 / 50Hz @ $2000
	           (refresh60 ? 4'b0001 : 4'b1100);     // 40-col: 60Hz @ $0800 / 50Hz @ $6000
wire [14:0] cpu_rom_addr = editor_sel ? {ed_base, addr[10:0]} : addr[14:0];

dpram #(.addr_width(15), .mem_init_file("./roms/pet-universal.mif")) rom
(
	.q_a(rom_data),
	.q_b(chardata),
	.data_a(dma_din),
	.wren_a(rom_wr),
	.address_a(rom_wr ? dma_addr[14:0] : cpu_rom_addr), // DMA load over the full 32 KB; editor window remapped by mode80
	.address_b({5'b1110_1,charaddr}), 
	.clock(clk)
);
	
//////////////////////////////////////////////////////////////
// Pet RAM and video RAM.  Video RAM is dual ported.
//////////////////////////////////////////////////////////////
wire [7:0] 	ram_data;
wire [7:0] 	vram_data;
wire [7:0] 	video_data;
// Video RAM read address: CRTC video path or fixed-timing path, selected by crtc_off.
wire [10:0] video_addr_crtc;
wire [10:0] video_addr_fixed;
wire [10:0] video_addr = crtc_off ? video_addr_fixed : video_addr_crtc;

wire	ram_we  = we && ~addr[15];

//32KB RAM
dpram #(.addr_width(15)) ram
(
	.clock(clk),

	.q_a(ram_data),
	.data_a(data_in),
	.address_a(addr[14:0]),
	.wren_a(ram_we),

	.q_b(dma_dout),
	.data_b(dma_din),
	.address_b(dma_addr[14:0]),
	.wren_b(dma_we & ~dma_addr[15])
);

//////////////////////////////////////////////////////////////
// 8096-style 64 KB RAM expansion (write-only $FFF0 banking).
// When exp_active, the upper 32 KB ($8000-$FFFF) is overlaid by the expansion
// banks, except the screen ($8000-$8FFF) and I/O ($E800-$EFFF) peek-through
// windows.  exp_map = "this CPU access targets expansion RAM".  With exp_en=0
// (or before software writes $FFF0) all these are 0 and the decode collapses
// to the plain 8032 configuration.
//////////////////////////////////////////////////////////////
wire [7:0] exp_data;
wire       exp_map, exp_active, exp_screen_pt, exp_io_pt;

petexp exp
(
	.clk(clk),
	.reset(reset),
	.exp_en(exp_en),

	.addr(addr),
	.data_in(data_in),
	.we(we),
	.data_out(exp_data),

	.exp_map(exp_map),
	.active(exp_active),
	.screen_pt(exp_screen_pt),
	.io_pt(exp_io_pt)
);

// CPU writes the screen RAM only while the screen is visible to the CPU: plain
// config, or expansion active with screen peek-through.  (The video path always
// reads the screen RAM regardless of the CPU's view.)
wire	vram_we = we && (addr[15:12] == 4'h8) && (!exp_active || exp_screen_pt);

// Separate video RAM (universal board): 2KB dual-port.  40 col = 1KB+mirror,
// 80 col = 2KB linear (even/odd).  Region select ($8xxx) stays here; only
// A[10:0] is passed, so A[11] of the 4KB window is unused.  petvram drops A[10]
// in 40-col for the 1 KB mirror.
petvram vram
(
	.clk(clk),
	.mode80(mode80),

	.cpu_addr(addr[10:0]),
	.cpu_data_in(data_in),
	.cpu_we(vram_we),
	.cpu_data_out(vram_data),

	.video_addr(video_addr),
	.video_data(video_data)
);

//////////////////////////////////////
// Video hardware.
//////////////////////////////////////
// Two video paths share the screen RAM and char ROM read buses.  crtc_off selects
// which one drives the address ports (above) and the pixel/sync/retrace outputs
// (below).  The unselected path keeps running but its outputs are ignored.

// --- CRTC 6545 (UM6845R) path: timing from petuniversal_io, consumed by petvideo ---
wire        crtc_de, crtc_hde, crtc_vde, crtc_hsync, crtc_vsync, crtc_cursor;
wire [13:0] crtc_ma;
wire  [4:0] crtc_ra;

wire 	video_blank; // PIA1 CA2 screen blank (driven by io)
// video_gfx (VIA CA2 graphics/lower-case select, driven by io) is declared earlier,
// next to the char ROM address, where it selects the charset half.

wire        pix_crtc, de_crtc, hs_crtc, vs_crtc, hb_crtc, vb_crtc, von_crtc;

petvideo vid
(
	.clk       (clk),
	.ce_dot    (ce_dot),
	.ce_1m     (ce_1m),
	.mode80    (mode80),
	.reset     (reset),

	.crtc_ma   (crtc_ma),
	.crtc_ra   (crtc_ra),
	.crtc_de   (crtc_de),
	.crtc_hde  (crtc_hde),
	.crtc_vde  (crtc_vde),
	.crtc_hsync(crtc_hsync),
	.crtc_vsync(crtc_vsync),

	.video_addr(video_addr_crtc),
	.video_data(video_data),
	.charaddr  (charaddr_crtc),
	.chardata  (chardata),

	.pix       (pix_crtc),
	.de_out    (de_crtc),
	.HSync     (hs_crtc),
	.VSync     (vs_crtc),
	.HBlank    (hb_crtc),
	.VBlank    (vb_crtc),
	.video_on  (von_crtc)
);

// --- Fixed-timing path: free-running 40-col raster, no CRTC (pre-CRTC PET) ---
wire        pix_fixed, hs_fixed, vs_fixed, hb_fixed, vb_fixed, von_fixed;

petvideo_fixedclock vid_fixed
(
	.clk        (clk),
	.ce_dotp    (ce_vidp),
	.ce_dotn    (ce_vidn),
	.refresh60  (refresh60),
	.reset      (reset),

	.video_blank(video_blank),
	.video_gfx  (video_gfx),

	.video_addr (video_addr_fixed),
	.video_data (video_data),
	.charaddr   (charaddr_fixed),
	.chardata   (chardata),

	.pix        (pix_fixed),
	.HSync      (hs_fixed),
	.VSync      (vs_fixed),
	.HBlank     (hb_fixed),
	.VBlank     (vb_fixed),
	.video_on   (von_fixed)
);

// --- Output select.  video_on drives the retrace IRQ (PIA1 CB1 / VIA PB5);
//     de is unused downstream and is synthesised from the blanks here. ---
wire        video_on = crtc_off ? von_fixed : von_crtc;
assign pix    = crtc_off ? pix_fixed             : pix_crtc;
assign de     = crtc_off ? (~hb_fixed & ~vb_fixed) : de_crtc;
assign HSync  = crtc_off ? hs_fixed              : hs_crtc;
assign VSync  = crtc_off ? vs_fixed              : vs_crtc;
assign HBlank = crtc_off ? hb_fixed              : hb_crtc;
assign VBlank = crtc_off ? vb_fixed              : vb_crtc;

////////////////////////////////////////////////////////
// I/O hardware
////////////////////////////////////////////////////////
wire [7:0] 	io_read_data;
// I/O responds in plain config, or with expansion active + I/O peek-through.
// With expansion active and peek-through off, $E800-$EFFF is bank RAM instead.
wire        io_sel = (addr[15:8] == 8'hE8) && (!exp_active || exp_io_pt);

petuniversal_io io
(
	.*,
	.ce_cpu(ce_cpu),    // PIA/VIA on the CPU enable (turbo)
	.ce_crtc(ce_1m),    // CRTC on the fixed 1 MHz CCLK
	.data_out(io_read_data),
	.data_in(data_in),
	.addr(addr[10:0]),
	.cs(io_sel),
	.video_sync(video_on)
);

/////////////////////////////////////
// Read data mux (to CPU)
/////////////////////////////////////
always @(*)
if (exp_map) data_out = exp_data;       // 8096 expansion bank overlays the upper 32 KB
else
casex(addr[15:11])
	5'b1111_x: data_out = rom_data;     // F000-FFFF
	5'b1110_1: data_out = io_read_data; // E800-EFFF I/O (ROM contains chargen here, not accessible by CPU)
	5'b1110_0: data_out = rom_data;     // E000-E7FF
	5'b110x_x: data_out = rom_data;     // C000-DFFF
	5'b1011_x: data_out = rom_data;		// B000-BFFF BASIC
	5'b1010_x: data_out = rom_data;		// A000-AFFF OPT ROM 2
	5'b1001_x: data_out = rom_data;		// 9000-9FFF OPT ROM 1
	5'b1000_x: data_out = vram_data;    // 8000-8FFF VIDEO RAM (mirrored several times)
	5'b0xxx_x: data_out = ram_data;     // 0000-7FFF 32KB RAM
	default:   data_out = 8'h55;
endcase

endmodule // petuniversal_hw
