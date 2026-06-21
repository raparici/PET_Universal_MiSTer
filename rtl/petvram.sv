`timescale 1ns / 1ps
//============================================================================
//  PET universal board (40/80 col) separate video RAM.
//
//  The screen RAM is physically separate: the CPU sees it at $8000, the CRTC
//  video path reads it independently.  2 KB true dual-port BRAM (port A = CPU,
//  port B = video read), so the real board's Phi2 access mux isn't needed.
//  40 col: 1 KB at $8000-$83FF mirrored at $8400-$87FF (A10 dropped); video
//          fetches ram[MA].  80 col: 2 KB linear, A0 = even/odd byte; video
//          fetches ram[2*MA] (even, first) then ram[2*MA+1] (odd).
//  Video port is 8-bit byte-addressed; the 80-col 16-bit/column read is the
//  video path fetching the two consecutive bytes.
//
//  Copyright (C) 2026 Ruben Aparicio
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.  Distributed WITHOUT ANY WARRANTY; see the GNU GPL.
//============================================================================

module petvram
(
	input            clk,
	input            mode80,      // 0 = 40 col (1 KB + mirror), 1 = 80 col (2 KB linear)

	// port A = CPU.  addr/we already region-decoded ($8xxx) by the parent.
	input  [10:0]    cpu_addr,    // A[10:0] within the $8xxx window
	input  [7:0]     cpu_data_in,
	input            cpu_we,
	output [7:0]     cpu_data_out,

	// port B = video read (byte addressed), driven by the video path.
	input  [10:0]    video_addr,
	output [7:0]     video_data
);

// 40 col: drop A[10] on both ports so $8400-$87FF mirrors the 1 KB screen at $8000.
// 80 col: full 11 bits = linear 2 KB.
wire [10:0] cpu_a   = mode80 ? cpu_addr   : {1'b0, cpu_addr[9:0]};
wire [10:0] video_a = mode80 ? video_addr : {1'b0, video_addr[9:0]};

// 2 KB dual-port BRAM (bram.vhd / altsyncram).  port B = read-only video port.
dpram #(.addr_width(11)) ram
(
	.clock(clk),

	.address_a(cpu_a),
	.data_a(cpu_data_in),
	.wren_a(cpu_we),
	.q_a(cpu_data_out),
	.enable_a(1'b1),
	.cs_a(1'b1),

	.address_b(video_a),
	.data_b(8'h00),
	.wren_b(1'b0),
	.q_b(video_data),
	.enable_b(1'b1),
	.cs_b(1'b1)
);

endmodule // petvram
