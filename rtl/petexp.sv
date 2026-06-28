`timescale 1ns / 1ps
//============================================================================
//  PET 8096 64 KB RAM expansion (memory banking).
//
//  Adds a 64 KB expansion that overlays the upper 32 KB of the CPU address
//  space ($8000-$FFFF) through a write-only control register at $FFF0, exactly
//  like the original 8096 internal expansion board.  Total system RAM becomes
//  96 KB (32 KB main at $0000-$7FFF + 64 KB expansion).  At reset the control
//  register is 0, so the machine is a plain 8032 ("31743 BYTES FREE"); software
//  (e.g. LOS-96, or a machine-code program) activates the banking by writing
//  $FFF0.  When the expansion is disabled (OSD) the register is never latched
//  and the decode collapses to the plain configuration.
//
//  The 64 KB is four 16 KB banks.  The $8000-$BFFF window maps to bank 0 or 2,
//  the $C000-$FFFF window to bank 1 or 3:
//
//    $8000     $9000               $C000           $E800    $F000     $FFFF
//    !----------------------------!!--------------------------------------!
//            bank 0 or 2                       bank 1 or 3
//    !--------!                                      !-------!
//      screen                                          I/O          (peek-through)
//
//  Flat expansion address (A = CPU address):
//    exp_addr = { (A[14] ? bankC : bank8), A[14:0] }
//  A[14] selects the window (0 = $8xxx-$Bxxx, 1 = $Cxxx-$Fxxx) and its bank bit;
//  the low 15 bits index the chosen 32 KB half.  This places bank 0/1/2/3 at
//  expansion offsets $0000/$4000/$8000/$C000 respectively.
//
//  $FFF0 control register (write-only):
//    bit 7  master enable     0 = plain 8032 config (all other bits ignored)
//    bit 6  I/O peek-through   1 = $E800-$EFFF stays I/O instead of bank RAM
//    bit 5  screen peek-through 1 = $8000-$8FFF stays screen RAM instead of bank
//    bit 4  unused
//    bit 3  bank for $C000-$FFFF  (0 = bank 1, 1 = bank 3)
//    bit 2  bank for $8000-$BFFF  (0 = bank 0, 1 = bank 2)
//    bit 1  write protect the $C000-$FFFF bank
//    bit 0  write protect the $8000-$BFFF bank
//
//  Copyright (C) 2026 Ruben Aparicio.
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.  Distributed WITHOUT ANY WARRANTY; see the GNU GPL.
//============================================================================

module petexp
(
	input            clk,
	input            reset,
	input            exp_en,        // OSD: 64 KB expansion board present

	input  [15:0]    addr,          // CPU address
	input  [7:0]     data_in,       // CPU write data
	input            we,            // CPU write
	output [7:0]     data_out,      // expansion RAM read data (registered)

	output           exp_map,       // current CPU access maps to expansion RAM
	output           active,        // expansion mapping in effect (enable bit set)
	output           screen_pt,     // screen peek-through enabled
	output           io_pt          // I/O peek-through enabled
);

// --- $FFF0 control register (write-only) ---
// The board always intercepts $FFF0 writes while present, even before it is
// active (this is how software enables it) and regardless of write protect.
reg [7:0] map_reg;
always @(posedge clk) begin
	if (reset)                                 map_reg <= 8'h00;
	else if (exp_en && we && addr == 16'hFFF0) map_reg <= data_in;
end

assign active    = exp_en & map_reg[7];
assign io_pt     = map_reg[6];
assign screen_pt = map_reg[5];

wire bank8 = map_reg[2];   // $8000-$BFFF: bank 0 (0) / bank 2 (1)
wire bankC = map_reg[3];   // $C000-$FFFF: bank 1 (0) / bank 3 (1)

// --- window decode ---
// A CPU access maps to expansion RAM when the expansion is active, the address
// is in the upper 32 KB, and it is not in an enabled peek-through window.
wire screen_win = (addr[15:12] == 4'h8);        // $8000-$8FFF
wire io_win     = (addr[15:11] == 5'b1110_1);   // $E800-$EFFF
assign exp_map = active & addr[15]
               & ~(screen_win & screen_pt)
               & ~(io_win & io_pt);

// per-window write protect: bit0 protects $8000-$BFFF, bit1 protects $C000-$FFFF
wire wp     = addr[14] ? map_reg[1] : map_reg[0];
wire exp_we = we & exp_map & ~wp;

// Flat 64 KB address: top bit = the window's bank select, low 15 bits = CPU addr.
wire [15:0] exp_addr = { (addr[14] ? bankC : bank8), addr[14:0] };

// 64 KB expansion RAM.  CPU-only: the video path reads the (separate) screen RAM,
// so only port A is used here; port B is tied off.
wire [7:0] unused_qb;
dpram #(.addr_width(16)) expram
(
	.clock(clk),

	.address_a(exp_addr),
	.data_a(data_in),
	.wren_a(exp_we),
	.q_a(data_out),
	.enable_a(1'b1),
	.cs_a(1'b1),

	.address_b(16'd0),
	.data_b(8'h00),
	.wren_b(1'b0),
	.q_b(unused_qb),
	.enable_b(1'b1),
	.cs_b(1'b1)
);

endmodule // petexp
