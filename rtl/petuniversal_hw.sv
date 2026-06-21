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
	input            clk,
	input            ce_7mp,
	input            ce_7mn,
	input            ce_cpu,      // CPU/Phi2 enable (PIA/VIA), scales with turbo
	input            ce_1m,       // CRTC CCLK (1 MHz, fixed)
	input            ce_dot,      // pixel/dot-clock enable (8 MHz 40 col / 16 MHz 80 col)
	input            reset
);

/////////////////////////////////////////////////////////////
// Pet ROMS incuding character ROM.  Character data is read
// out second port.  This brings total ROM to 16K which is
// easy to arrange.
/////////////////////////////////////////////////////////////
wire [7:0]	rom_data;

wire [10:0] charaddr;
wire [7:0] 	chardata;

wire rom_wr = dma_we & dma_addr[15];

// CPU $E000-$E7FF = screen editor.  the system ROM holds both editors; in 80 col
// the window is remapped (one A14 apart) to the 80-col copy.
wire        editor_sel   = (addr[15:11] == 5'b1110_0);   // $E000-$E7FF
wire [14:0] cpu_rom_addr = (editor_sel & mode80) ? {1'b0, addr[13:0]} : addr[14:0];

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
wire [10:0] video_addr;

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

wire	vram_we = we && (addr[15:12] == 4'h8);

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
// CRTC 6545 (UM6845R) timing: driven by petuniversal_io, consumed by petvideo
wire        crtc_de, crtc_hde, crtc_vde, crtc_hsync, crtc_vsync, crtc_cursor;
wire [13:0] crtc_ma;
wire  [4:0] crtc_ra;

wire	video_on;    // high during display; drives the retrace IRQ (PIA1 CB1 / VIA PB5)
wire 	video_blank; // PIA1 CA2 screen blank (driven by io)
wire	video_gfx;	 // VIA CA2 (driven by io; the charset half is selected by MA13)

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

	.video_addr(video_addr),
	.video_data(video_data),
	.charaddr  (charaddr),
	.chardata  (chardata),

	.pix       (pix),
	.de_out    (de),
	.HSync     (HSync),
	.VSync     (VSync),
	.HBlank    (HBlank),
	.VBlank    (VBlank),
	.video_on  (video_on)
);

////////////////////////////////////////////////////////
// I/O hardware
////////////////////////////////////////////////////////
wire [7:0] 	io_read_data;
wire        io_sel = addr[15:8] == 8'hE8;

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
