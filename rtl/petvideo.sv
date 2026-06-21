`timescale 1ns / 1ps
//============================================================================
//  PET universal board (40/80 col) video path.
//
//  CRTC 6545 (UM6845R) timing -> video RAM (petvram) + char ROM -> pixel stream.
//  40 col: 1 byte/column, 8 px.  80 col: even ram[2*MA] then odd ram[2*MA+1],
//  16 px, even char on the left.  MA[13] = charset half, RA>=8 blanks the line,
//  byte[7] = reverse video.  1-column display latency.
//  Clock enables: ce_dot per pixel (8/16 MHz), ce_1m per column (= CRTC CLKEN,
//  a subset of ce_dot); clk runs >= 2x ce_dot.
//
//  Copyright (C) 2026 Ruben Aparicio
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.  Distributed WITHOUT ANY WARRANTY; see the GNU GPL.
//============================================================================

module petvideo
(
	input            clk,
	input            ce_dot,        // dot-clock enable (one pulse per pixel)
	input            ce_1m,         // CRTC column boundary (= CRTC CLKEN), coincides with ce_dot
	input            mode80,        // 0 = 40 col (8 px/col), 1 = 80 col (16 px/col)
	input            reset,

	// CRTC 6545 (UM6845R) timing inputs
	input  [13:0]    crtc_ma,
	input   [4:0]    crtc_ra,
	input            crtc_de,
	input            crtc_hde,      // horizontal display enable (HBlank source)
	input            crtc_vde,      // vertical display enable (VBlank source)
	input            crtc_hsync,
	input            crtc_vsync,

	// video RAM (petvram) read port, byte addressed
	output reg [10:0] video_addr,
	input      [7:0]  video_data,

	// Character ROM read port
	output reg [10:0] charaddr,
	input      [7:0]  chardata,

	// Pixel stream out (aligned together)
	output reg       pix,
	output reg       de_out,        // active-area marker, aligned with pix
	output reg       HSync,
	output reg       VSync,
	output reg       HBlank,
	output reg       VBlank,
	output           video_on       // high during display (retrace IRQ src; inverted VSync)
);

assign video_on = ~crtc_vsync;

// Current dot within the column.  ce_1m forces dot 0; ce_dot advances it.
reg  [3:0] dotcnt;
wire [3:0] cur_dot = ce_1m ? 4'd0 : dotcnt;
// Column boundary is taken from ce_1m directly (the CRTC CLKEN), so a dotcnt
// roll-over can never be mistaken for the start of a new column.
wire       load0   = ce_1m;                             // load even/40 char row at column start
wire       load1   = mode80 & (cur_dot == 4'd8);        // load odd char row (80 col mid-column)

// Per-column fetch buffers (filled during the column being fetched).
reg  [7:0] f_byte0, f_byte1;        // even/40 byte, odd byte
reg  [7:0] f_row0,  f_row1;         // even/40 charrom row, odd charrom row
reg        f_inv0,  f_inv1;         // per-char reverse (byte[7]) for each
reg        f_de, f_blank;            // column DE / RA>=8 blank
reg        f_hde, f_vde, f_hs, f_vs; // column HDE/VDE/HSYNC/VSYNC, same pipeline as f_de

// Display state for the column currently being shown (1-column delayed).
reg  [7:0] shifter;
reg        cur_inv;
reg  [7:0] d_row1;
reg        d_inv1;
reg        d_de, d_blank;
reg        d_hde, d_vde, d_hs, d_vs;

always @(posedge clk) begin
	if (reset) begin
		dotcnt <= 0;
		pix <= 0; de_out <= 0; HSync <= 0; VSync <= 0; HBlank <= 1; VBlank <= 1;
		shifter <= 0; cur_inv <= 0;
		video_addr <= 0; charaddr <= 0;
		f_byte0 <= 0; f_byte1 <= 0; f_row0 <= 0; f_row1 <= 0;
		f_inv0 <= 0; f_inv1 <= 0; f_de <= 0; f_blank <= 0;
		d_row1 <= 0; d_inv1 <= 0; d_de <= 0; d_blank <= 0;
		f_hde <= 0; f_vde <= 0; f_hs <= 0; f_vs <= 0;
		d_hde <= 0; d_vde <= 0; d_hs <= 0; d_vs <= 0;
	end
	else if (ce_dot) begin
		dotcnt <= ce_1m ? 4'd1 : dotcnt + 4'd1;

		// fetch this column's char(s) (shown next column).  start at dot 1, not 0:
		// the CRTC updates MA/RA/DE on the ce_1m edge so they're stale at dot 0.
		// memories read 1 dot after the address (clk >= 2x ce_dot).
		case (cur_dot)
			4'd1: begin
				video_addr <= mode80 ? {crtc_ma[9:0], 1'b0} : {1'b0, crtc_ma[9:0]};
				f_de    <= crtc_de;
				f_blank <= (crtc_ra >= 5'd8);
				f_hde <= crtc_hde; f_vde <= crtc_vde;   // sync/blank ride the pixel pipeline
				f_hs  <= crtc_hsync; f_vs <= crtc_vsync;
			end
			4'd2: begin
				f_byte0  <= video_data;                                    // even/40 byte
				charaddr <= {crtc_ma[13], video_data[6:0], crtc_ra[2:0]};  // even/40 charaddr
				if (mode80) video_addr <= {crtc_ma[9:0], 1'b1};            // odd byte addr
			end
			4'd3: begin
				f_row0 <= chardata;                                        // even/40 row
				f_inv0 <= f_byte0[7];
				if (mode80) begin
					f_byte1  <= video_data;                                // odd byte
					charaddr <= {crtc_ma[13], video_data[6:0], crtc_ra[2:0]};
				end
			end
			4'd4: if (mode80) begin
				f_row1 <= chardata;                                        // odd row
				f_inv1 <= f_byte1[7];
			end
			default: ;
		endcase

		// display the previous column.  at a load point read the fresh f_* to dodge the
		// boundary NBA race; latch the rest into d_* for the column.  blanking/sync ride
		// the SAME 1-column pipeline as the pixels, so they stay aligned with de_out:
		// HBlank/VBlank are exactly the CRTC display enables, and sync is gated into the
		// blank so a wide HSync (the 40-col editor sets R3=15, which wraps past the line
		// end into the next line's active columns) can never blank or cut active pixels.
		begin : display
			reg pix_bit, inv_now, de_now, blank_now, hde_now, vde_now, hs_now, vs_now;
			pix_bit   = load0 ? f_row0[7] : load1 ? d_row1[7] : shifter[7];
			inv_now   = load0 ? f_inv0    : load1 ? d_inv1    : cur_inv;
			de_now    = load0 ? f_de      : d_de;
			blank_now = load0 ? f_blank   : d_blank;
			hde_now   = load0 ? f_hde     : d_hde;
			vde_now   = load0 ? f_vde     : d_vde;
			hs_now    = load0 ? f_hs      : d_hs;
			vs_now    = load0 ? f_vs      : d_vs;

			pix    <= (de_now & ~blank_now) ? (pix_bit ^ inv_now) : 1'b0;
			de_out <= de_now & ~blank_now;

			HSync  <= hs_now & ~hde_now;  // sync confined to the blank region
			VSync  <= vs_now & ~vde_now;
			HBlank <= ~hde_now;
			VBlank <= ~vde_now;

			if (load0) begin
				shifter <= {f_row0[6:0], 1'b0};
				cur_inv <= f_inv0;
				// latch the rest of this displayed column
				d_row1  <= f_row1;
				d_inv1  <= f_inv1;
				d_de    <= f_de;
				d_blank <= f_blank;
				d_hde   <= f_hde;
				d_vde   <= f_vde;
				d_hs    <= f_hs;
				d_vs    <= f_vs;
			end
			else if (load1) begin
				shifter <= {d_row1[6:0], 1'b0};
				cur_inv <= d_inv1;
			end
			else begin
				shifter <= {shifter[6:0], 1'b0};
			end
		end
	end
end

endmodule // petvideo
