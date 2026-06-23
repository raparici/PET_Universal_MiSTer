`timescale 1ns / 1ps
//============================================================================
//  Fixed-clock 40-column PET video (no CRTC).
//
//  Free-running raster: 448 x 318 (~50 Hz PAL) or 448 x 266 (~59.7 Hz NTSC), 40x25 chars, 8 scanlines/char,
//  all hard-wired (the pre-CRTC PET).  Used when the CRTC is switched off; the
//  CRTC video path (petvideo) is left untouched.  hc advances on ce_dotp; sync
//  edges and the pixel shift register update on ce_dotn (the two dot phases).
//  charaddr = {video_gfx, code, row}; video_data[7] = per-character reverse;
//  video_blank (PIA1 CA2) forces black; video_on = vertical retrace -> frame IRQ
//  (PIA1 CB1 / VIA PB5).  reset clears the raster so the first displayed frame is
//  whole (clean scandoubler/HDMI lock when entering this mode).
//
//  Fixed-timing video generator originally by Thomas Skibo (Pet2001); synchronous
//  reset added.
//============================================================================
//
// Copyright (C) 2011, Thomas Skibo.  All rights reserved.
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
//============================================================================

module petvideo_fixedclock
(
	output         pix,
	output reg     HSync,
	output reg     VSync,
	output reg     HBlank,
	output reg     VBlank,

	output [10:0]  video_addr,	// Video RAM interface
	input  [7:0]   video_data,

	output [10:0]  charaddr,	// Char ROM interface
	input  [7:0]   chardata,
	output         video_on,	// vertical-retrace strobe (frame IRQ source)
	input          video_blank,
	input          video_gfx,
	input          clk,
	input          ce_dotp,		// dot-clock phase 0 (advances hc/vc)
	input          ce_dotn,		// dot-clock phase 1 (sync edges + pixel shift)
	input          refresh60,	// 0 = 318 lines (~50 Hz PAL), 1 = 262 lines (~60 Hz NTSC)
	input          reset
);

assign video_on   = (vc < 200);
assign video_addr = {vc[8:3], 5'b00000}+{vc[8:3], 3'b000}+hc[8:3];  // row*40 + col
assign charaddr   = {video_gfx, video_data[6:0], vc[2:0]};

reg  [8:0] hc;
reg  [8:0] vc;

always @(posedge clk) begin
	if(reset) begin
		hc <= 0; vc <= 0; HSync <= 0; VSync <= 0;
	end else begin
		if(ce_dotp) begin
			hc <= hc + 1'd1;
			if(hc == 447) begin
				hc <=0;
				vc <= vc + 1'd1;
				// 318 lines -> ~50 Hz (PAL); 266 -> ~59.7 Hz (NTSC).  60 Hz uses 266 (not 262)
				// so the rate stays just BELOW the 60 Hz HDMI output base: the framework's
				// Vsync-adjust then tunes the HDMI PLL DOWN, not UP.  Tuning up past the base
				// can exceed the HDMI PLL range and fail to lock at cold boot (black screen).
				if(vc == (refresh60 ? 9'd265 : 9'd317)) vc <= 0;
			end
		end

		if(ce_dotn) begin
			if(hc == 358) begin
				HSync <= 1;
				if(vc == 225) VSync <= 1;
				if(vc == 234) VSync <= 0;
			end
			if(hc == 391) HSync <= 0;
		end
	end
end

reg [7:0] vdata;
reg       inv;
assign    pix = (vdata[7] ^ inv) & ~video_blank;

always @(posedge clk) begin
	if(reset) begin
		vdata <= 0; inv <= 0; HBlank <= 0; VBlank <= 0;
	end else if(ce_dotn) begin
		if(!hc[2:0]) begin
			{inv, vdata} <= ((hc<320) && (vc<200)) ? {video_data[7], chardata} : 9'd0;
			HBlank <= (hc>=320);
			VBlank <= (vc>=200);
		end else vdata <= {vdata[6:0], 1'b0};
	end
end

endmodule // petvideo_fixedclock
