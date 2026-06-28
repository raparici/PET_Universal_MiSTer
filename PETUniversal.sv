//============================================================================
//  PET Universal Board (40/80 col, CRTC 6545)
//
//  Derived from PET2001_MiSTer.
//  Port to MiSTer
//  Copyright (C) 2017-2019 Sorgelig
//	Extension to Basic v4, 32KB RAM and Loader fix by raparici
//	Universal Board (40/80 col, CRTC 6545) evolution by raparici, 2026
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//============================================================================

module emu
(
	`include "sys/emu_ports.vh"
);

assign ADC_BUS  = 'Z;
assign USER_OUT = '1;
assign {UART_RTS, UART_TXD, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;

assign LED_USER  = tape_led | |drive_led | ioctl_download;
assign LED_DISK  = 0;
assign LED_POWER = 0;
assign BUTTONS   = 0;
assign VGA_SCALER= 0;
assign VGA_DISABLE = 0;
assign HDMI_FREEZE = 0;
assign HDMI_BLACKOUT = 0;
assign HDMI_BOB_DEINT = 0;

wire [1:0] ar = status[12:11];
video_freak video_freak
(
	.*,
	.VGA_DE_IN(VGA_DE),
	.VGA_DE(),
	.ARX((!ar) ? 12'd4 : (ar - 1'd1)),
	.ARY((!ar) ? 12'd3 : 12'd0),
	.CROP_SIZE(0),
	.CROP_OFF(0),
	.SCALE(status[14:13])
);

localparam NDRIVES=2;

`include "build_id.v" 
localparam CONF_STR = 
{
	"PET_Universal;;",
	"HAO[20],Drive #8 Type,8250,4040;",
	"H0H2S0,D80D82, Mount #8.0;",
	"H0H2S1,D80D82, Mount #8.1;",
	"H0h2S0,D64, Mount #8.0;",
	"H0h2S1,D64, Mount #8.1;",
	"H0-;",
	"HBO[21],Drive #9 Type,8250,4040;",
	"H1H3S2,D80D82, Mount #9.0;",
	"H1H3S3,D80D82, Mount #9.1;",
	"H1h3S2,D64, Mount #9.0;",
	"H1h3S3,D64, Mount #9.1;",
	"H1-;",
	"F1,TAPPRG;",
	"-;",
	"P1,Hardware;",
	"P1O[17:16],Enable Drive #8,If Mounted,Always,Never;",
	"P1O[19:18],Enable Drive #9,If Mounted,Always,Never;",
	"P1R[15],Reset Drives;",
	"P1-;",
	"P1O78,TAP mode,Fast,Normal,Normal+Sound;",
	"P1O9A,CPU Speed,Normal,x2,x4,x8;",
	"P1O[26],64KB RAM Expansion,Off,On;",
	"P1O3,Diag,Off,On(needs Reset);",
	"-;",
	"O2,Screen Color,White,Green;",
	"O[24:23],Video,2001/3032 (no CRTC),Fat 4032 (CRTC),8032 (CRTC);",
	"O[25],Refresh Rate,50Hz,60Hz;",
	"OBC,Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
	"O46,Scandoubler Fx,None,HQ2x,CRT 25%,CRT 50%,CRT 75%;",
	"ODE,Scale,Normal,V-Integer,Narrower HV-Integer,Wider HV-Integer;",
	"-;",
	"O[28:27],Charset ROM,Auto,Symbolic,Business;",
	"FC2,ROM,Load System ROM;",
	"-;",
	"R0,Reset;",
	"V,v",`BUILD_DATE
};

////////////////////   CLOCKS   ///////////////////

localparam CLK = 64_000_000;   // PLL output (rtl/pll/pll_0002.v); video clocks (1/8/16 MHz) derive from it

wire clk_sys;
wire pll_locked;
		
pll pll
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(clk_sys),
	.locked(pll_locked)
);

// Video mode (OSD).  0 = PET2001/3032 (no CRTC, fixed-timing 40-col video with the
// pre-CRTC editor ROM, for software incompatible with the CRTC machines); 1 = 4032
// (CRTC, 40 col); 2 = 8032 (CRTC, 80 col).  default 0.
wire [1:0] video_mode = status[24:23];
wire crtc_off = (video_mode == 2'd0);   // no CRTC: fixed video + pre-CRTC editor
wire mode80   = (video_mode == 2'd2);   // 80 columns (CRTC only)

// Refresh rate (OSD).  0 = 50 Hz (PAL), 1 = 60 Hz (NTSC).  CRTC modes: selects the
// editor ROM (the editor programs the CRTC timing).  no-CRTC mode: selects the fixed
// raster (318/262 lines).  default 0 (50 Hz, PAL).
wire refresh60 = status[25];

// 64 KB RAM expansion (OSD).  0 = plain machine, 1 = 8096-style internal expansion
// board with the write-only $FFF0 banking register.  default 0.  Purely additive:
// at reset the register is 0, so the machine boots as a plain 8032 until software
// (e.g. LOS-96) writes $FFF0.  Realistic target is the 8032 (80 col) = an 8096.
wire exp_en = status[26];

// Charset ROM (OSD).  characters-2 holds both PET character sets in its two halves
// (charrom A10): half 0 = Symbolic (graphics, upper-case + PETSCII graphics), half 1 =
// Business (text, lower/upper-case).  0 = Auto: the half follows VIA CA2 (the software
// graphics/text switch, POKE 59468), as on a real PET; 1 = force Symbolic; 2 = force
// Business (for software that doesn't set the mode itself).  Display only — independent
// of the keyboard matrix (which follows mode80), so the keymap is unaffected.
wire [1:0] charset_sel = status[28:27];

// a mode/refresh/expansion change swaps the editor ROM, video timing or memory map,
// so pulse reset to re-run the editor cold start (and clear $FFF0) for the new
// configuration.  ~64 us hold.
reg mode_change_rst = 0;
always @(posedge clk_sys) begin
	reg [3:0]  old_mode     = 0;
	reg [11:0] mode_rst_cnt = 0;   // ~64 us hold: margin for a clean cold reboot

	old_mode <= {exp_en, refresh60, video_mode};
	if (old_mode != {exp_en, refresh60, video_mode}) mode_rst_cnt <= 12'hFFF;
	else if (mode_rst_cnt)                            mode_rst_cnt <= mode_rst_cnt - 1'd1;

	mode_change_rst <= (old_mode != {exp_en, refresh60, video_mode}) || (mode_rst_cnt != 0);
end

reg reset = 1;
always @(posedge clk_sys) begin
	integer   initRESET = 10000000;
	reg [3:0] reset_cnt;

	if ((!(RESET || status[0] || buttons[1] || (ioctl_download && ioctl_index==2) || mode_change_rst) && reset_cnt==4'd14) && !initRESET)
		reset <= 0;
	else begin
		if(initRESET) initRESET <= initRESET - 1;
		reset <= 1;
		reset_cnt <= reset_cnt+4'd1;
	end
end

reg  ce_7mp;
reg  ce_7mn;
reg  ce_1m;
wire [6:0] cpu_rates[4] = '{63, 31, 15, 7};   // 1x/2x/4x/8x at 64 MHz -> ce_1m stays 1 MHz

always @(posedge clk_sys) begin
	reg  [2:0] div = 0;
	reg  [6:0] cpu_div = 0;
	reg  [6:0] cpu_rate = 63;

	div <= div + 1'd1;
	ce_7mp  <= !div[2] & !div[1:0];
	ce_7mn  <=  div[2] & !div[1:0];
	
	cpu_div <= cpu_div + 1'd1;
	if(cpu_div == cpu_rate) begin
		cpu_div  <= 0;
		// IEEE transfer in progress -> 1 MHz (rate 63): the drives run at a fixed
		// rate and the KERNAL's IEEE timing is 1 MHz-relative, so turbo would break
		// disk access.  No effect at 1x or when the bus is idle.
		cpu_rate <= (tape_active && !status[8:7]) ? 7'd2 :
		            ieee_active                   ? 7'd63 : cpu_rates[status[10:9]];
	end
	ce_1m <= ~(tape_active & ~ram_ready) && !cpu_div;
end

// video clock enables from clk_sys (64 MHz): ce_1m_vid (/64 = 1 MHz CCLK) aligned
// with a ce_dot (/8 = 8 MHz 40 col, /4 = 16 MHz 80 col).  fixed, separate from CPU ce_1m.
reg ce_dot;
reg ce_1m_vid;
always @(posedge clk_sys) begin
	reg [6:0] cclk_div;   // 0..63 (64 clks = 1 us = CCLK period)
	reg [3:0] dot_div;    // clks within one dot

	ce_dot    <= 0;
	ce_1m_vid <= 0;
	if (cclk_div == 7'd63) begin
		cclk_div  <= 0;
		dot_div   <= 0;
		ce_dot    <= 1;   // column boundary: dot and CCLK coincide
		ce_1m_vid <= 1;
	end else begin
		cclk_div <= cclk_div + 1'd1;
		if (dot_div >= (mode80 ? 4'd3 : 4'd7)) begin dot_div <= 0; ce_dot <= 1; end
		else                                        dot_div <= dot_div + 1'd1;
	end
end

// Fixed-video dot clock (crtc_off path): two ~7.1 MHz phases (clk_sys/9) giving a
// 448x318 raster ~= 50 Hz (PAL) or 448x266 ~= 59.7 Hz (NTSC, kept just below 60 Hz so
// the HDMI Vsync-adjust tunes down, not up), independent of the CRTC dot clock.  ce_vidp
// advances the raster counters; ce_vidn (4 clks later) updates sync edges and the shifter.
reg ce_vidp;
reg ce_vidn;
always @(posedge clk_sys) begin
	reg [3:0] vdiv = 0;   // 0..8 (9 clks = one dot period)

	ce_vidp <= 0;
	ce_vidn <= 0;
	if (vdiv == 4'd8) vdiv <= 0;
	else              vdiv <= vdiv + 1'd1;
	if (vdiv == 4'd0) ce_vidp <= 1;
	if (vdiv == 4'd4) ce_vidn <= 1;
end


///////////////////////////////////////////////////
// RAM
///////////////////////////////////////////////////

wire ram_ready;
assign DDRAM_CLK = clk_sys;

ddram ram
(
	.*,

	.reset(RESET),
	
	.dout(tape_data),
	.din (ioctl_dout),
	.addr(ioctl_download ? ioctl_addr : tape_addr),
	.we( ioctl_download && ioctl_wr && (ioctl_index == 1)),
	.rd(!ioctl_download && tape_rd),

	.ready(ram_ready)
);

always @(posedge clk_sys) begin
	reg old_ready, old_reset;

	old_ready <= ram_ready;
	old_reset <= reset;

	if(~old_reset && reset) ioctl_wait <= 0;
	if(ioctl_wr && (ioctl_index == 1)) ioctl_wait <= 1;
	else if(ioctl_wait && (~old_ready & ram_ready)) ioctl_wait <= 0;
end


///////////////////////////////////////////////////

localparam NDU = NDRIVES*2;

wire [31:0] status;
wire  [1:0] buttons;

wire        ioctl_download;
wire  [7:0] ioctl_index;
wire        ioctl_wr;
wire [24:0] ioctl_addr;
wire  [7:0] ioctl_dout;
reg         ioctl_wait = 0;
wire [10:0] ps2_key;
wire        forced_scandoubler;

wire    [31:0] sd_lba[NDU];
wire     [5:0] sd_blk_cnt[NDU];
wire [NDU-1:0] sd_rd;
wire [NDU-1:0] sd_wr;
wire [NDU-1:0] sd_ack;
wire    [12:0] sd_buff_addr;
wire     [7:0] sd_buff_dout;
wire     [7:0] sd_buff_din[NDU];
wire           sd_buff_wr;
wire [NDU-1:0] img_mounted;
wire    [31:0] img_size;
wire           img_readonly;

hps_io #(.CONF_STR(CONF_STR), .VDNUM(NDU), .BLKSZ(1)) hps_io
(
	.clk_sys(clk_sys),
	.HPS_BUS(HPS_BUS),

	.buttons(buttons),
	.status(status),
	.status_menumask({
		/* 3 */ status[21], // drive #9 type
		/* 2 */ status[20], // drive #8 type
		/* 1 */ status[19], // drive #9 enabled
		/* 0 */ status[17], // drive #8 enabled
	}),
	.forced_scandoubler(forced_scandoubler),

	.sd_lba(sd_lba),
	.sd_blk_cnt(sd_blk_cnt),
	.sd_rd(sd_rd),
	.sd_wr(sd_wr),
	.sd_ack(sd_ack),

	.sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din(sd_buff_din),
	.sd_buff_wr(sd_buff_wr),
	.img_mounted(img_mounted),
	.img_size(img_size),
	.img_readonly(img_readonly),

	.ps2_key(ps2_key),

	.ioctl_download(ioctl_download),
	.ioctl_index(ioctl_index),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_wait(ioctl_wait)
);


///////////////////////////////////////////////////
// CPU
///////////////////////////////////////////////////

wire [15:0] addr;
wire  [7:0] cpu_data_out;
wire  [7:0] cpu_data_in;
wire        rnw;

wire we = ~rnw;
wire irq;

T65 cpu
(
    .Mode(0),
    .Res_n(~reset),
    .Enable(ce_1m),
    .Clk(clk_sys),
    .Rdy(1),
    .Abort_n(1),
    .IRQ_n(~irq),
    .NMI_n(1),
    .SO_n(1),
    .R_W_n(rnw),
    .A(addr),
    .DI(cpu_data_in),
    .DO(cpu_data_out)
);


///////////////////////////////////////////////////
// Commodore Pet hardware
///////////////////////////////////////////////////

wire pix;
wire HSync, VSync;
wire audioDat;

assign CLK_VIDEO = clk_sys;
wire HBlank, VBlank;

petuniversal_hw hw
(
	.*,
	.clk(clk_sys),

	.data_out(cpu_data_in),
	.data_in(cpu_data_out),

	.cass_motor_n(),
	.cass_write(tape_write),
	.audio(audioDat),
	.cass_sense_n(0),
	.cass_read(tape_audio),
	.diag_l(!status[3]),
	
	.ieee_i(ieee_bus_te),
	.ieee_o(ieee_bus_dc),

	.dma_addr(dl_addr),
	.dma_din(dl_data),
	.dma_dout(),
	.dma_we(dl_wr),

	.clk_speed(0),
	.clk_stop(0),

	.ce_cpu(ce_1m),      // PIA/VIA on the (turbo) CPU enable
	.ce_1m(ce_1m_vid),   // CRTC/video CCLK (fixed 1 MHz)
	.ce_dot(ce_dot),
	.ce_vidp(ce_vidp),   // fixed-video dot phases (crtc_off path)
	.ce_vidn(ce_vidn),
	.de(),

	.crtc_off(crtc_off),   // Video=2001/3032: bypass CRTC -> fixed-timing 40-col video
	.refresh60(refresh60), // 50/60 Hz: CRTC editor ROM select + fixed-raster select
	.mode80(mode80),       // Video=8032: 80 columns (CRTC only)
	.exp_en(exp_en),       // 64 KB RAM expansion (8096-style $FFF0 banking)
	.charset_sel(charset_sel) // Charset ROM: 0=Auto(CA2), 1=Symbolic, 2=Business
);


////////////////////////////////////////////////////////////////////
// Loading
////////////////////////////////////////////////////////////////////

reg  [15:0] dl_addr;
reg   [7:0] dl_data;
reg         dl_wr;

always @(posedge clk_sys) begin
	reg        old_download = 0;
	reg  [3:0] state = 0;
	reg [15:0] addr;

	dl_wr <= 0;
	old_download <= ioctl_download;

	if(ioctl_download && (ioctl_index == 8'h41)) begin
		state <= 0;
		if(ioctl_wr) begin  
			     if(ioctl_addr == 0) addr[7:0]  <= ioctl_dout;
			else if(ioctl_addr == 1) addr[15:8] <= ioctl_dout;
			else begin
				if(addr<'h8000) begin
					dl_addr <= addr;
					dl_data <= ioctl_dout;
					dl_wr   <= 1;
					addr    <= addr + 1'd1;
				end
			end
		end
	end

	if(old_download && ~ioctl_download && (ioctl_index == 8'h41)) state <= 1;
	if(state) state <= state + 1'd1;

	case(state)
		 1: begin dl_addr <= 16'h2a; dl_data <= addr[7:0];  dl_wr <= 1; end
		 3: begin dl_addr <= 16'h2b; dl_data <= addr[15:8]; dl_wr <= 1; end
	endcase
	
	if(ioctl_download && ioctl_index==2) begin
		state <= 0;
		if(ioctl_wr) begin
			if(ioctl_addr<'h8000) begin
				dl_addr <= {1'b1,ioctl_addr[14:0]};
				dl_data <= ioctl_dout;
				dl_wr   <= 1;
			end
		end
	end
end

wire [2:0] scale = status[6:4];
wire [2:0] sl = scale ? scale - 1'd1 : 3'd0; 
assign VGA_SL = sl[1:0];
assign VGA_F1 = 0;


////////////////////////////////////////////////////////////////////
// Video
////////////////////////////////////////////////////////////////////	

video_mixer #(.HALF_DEPTH(1)) video_mixer
(
	.*,
	.ce_pix(crtc_off ? ce_vidp : ce_dot),   // CRTC dot clock, or ~7 MHz fixed-video clock when CRTC off

	.scandoubler(scale || forced_scandoubler),
	.hq2x(scale==1),
	.gamma_bus(),
	.freeze_sync(),

	.R({4{~status[2] & pix}}),
	.G({4{pix}}),
	.B({4{~status[2] & pix}})
);

 
////////////////////////////////////////////////////////////////////
// Audio
////////////////////////////////////////////////////////////////////		

wire [1:0] audio = {audioDat ^ tape_write, tape_audio & tape_active & (status[8:7] == 2)};
assign AUDIO_L = {audio, 12'd0};
assign AUDIO_R = AUDIO_L;
assign AUDIO_S = 0;
assign AUDIO_MIX = 0;

wire        tape_audio;
wire        tape_rd;
wire [24:0] tape_addr;
wire  [7:0] tape_data;
wire        tape_pause = 0;
wire        tape_active;
wire        tape_write;

tape tape(.*, .clk(clk_sys), .ioctl_download(ioctl_download && (ioctl_index==1)));

reg [18:0] act_cnt;
wire       tape_led = act_cnt[18] ? act_cnt[17:10] <= act_cnt[7:0] : act_cnt[17:10] > act_cnt[7:0];
always @(posedge clk_sys) if((|status[8:7] ? ce_1m : ce_7mp) && (tape_active || act_cnt[18] || act_cnt[17:0])) act_cnt <= act_cnt + 1'd1; 

//////////////////////////////////////////////////////////////////////
// IEEE Drives
//////////////////////////////////////////////////////////////////////

st_ieee_bus ieee_bus_te;
st_ieee_bus ieee_bus_dc;

// IEEE-488 transaction in progress = any handshake line asserted (lines are
// active-low, idle high).  Combined open-collector state of both drivers (PET via
// ieee_bus_dc, drives via ieee_bus_te).  Used to drop the CPU to 1 MHz during disk
// access so turbo doesn't break the (fixed-rate) drive handshake.
wire ieee_active = ~(ieee_bus_dc.atn & ieee_bus_dc.dav & ieee_bus_dc.nrfd & ieee_bus_dc.ndac & ieee_bus_dc.eoi
                   & ieee_bus_te.atn & ieee_bus_te.dav & ieee_bus_te.nrfd & ieee_bus_te.ndac & ieee_bus_te.eoi);

wire drive_reset = reset | status[15];
wire [1:0] drive_led;

reg [3:0] drive_mounted = 0;
always @(posedge clk_sys) begin 
	if(img_mounted[0]) drive_mounted[0] <= |img_size;
	if(img_mounted[1]) drive_mounted[1] <= |img_size;
	if(img_mounted[2]) drive_mounted[2] <= |img_size;
	if(img_mounted[3]) drive_mounted[3] <= |img_size;
end

ieee_drive #(.DRIVES(NDRIVES)) ieee_drive
(
	.*,
	.CLK(CLK),

	.reset({drive_reset | ((!status[19:18]) ? !drive_mounted[3:2] : status[19]),
		     drive_reset | ((!status[17:16]) ? !drive_mounted[1:0] : status[17])}),

	.pause(1'b0),

	.led(drive_led),

	.bus_i(ieee_bus_dc),
	.bus_o(ieee_bus_te),

	.drv_type(status[21:20]),

	.rom_wr(0),
	.rom_sel(0),
	.rom_addr(0),
	.rom_data(0)
);

//////////////////////////////////////////////////////////////////////
// PS/2 to PET keyboard interface
//////////////////////////////////////////////////////////////////////
wire [7:0] 	keyin;
wire [3:0] 	keyrow;	 
wire        shift_lock;

keyboard keyboard(.*, .clk(clk_sys), .mode80(mode80), .Fn(), .mod());

endmodule

module sram
(
	input        clk,

	input [15:0] addr,
	input  [7:0] din,
	input        we,
	output reg [7:0] dout
);

reg [7:0] data[65536];

always @(posedge clk) begin
	if(we) begin
		data[addr] <= din;
		dout <= din;
	end else begin
		dout <= data[addr];
	end
end

endmodule
