// Runs the FxAntic reference with the bus timing of a real Atari, and writes one line for each machine cycle.
// run.py gives the files and explains the trace. The PLL and the oscillator are replaced by clocks made here.
`timescale 1ns/1ns

module intOscSys(output clkout, input oscena);
	assign clkout = 1'b0;
endmodule

module iOscEpll(input inclk0, output c0, output c1, output locked);
	assign c0 = ref_tb.clk_main;
	assign c1 = ref_tb.clk_double;
	assign locked = 1'b1;
endmodule

module ref_tb;
	// 48 double clocks for a colour clock, 96 for a machine cycle. On the board they are 46 and 92, not locked to the colour clock
	reg clk_double = 1'b0;
	reg clk_main = 1'b0;
	always #1 clk_double = ~clk_double;
	always @(posedge clk_double) clk_main <= ~clk_main;

	integer pal = 1, cycles = 0, reads = 0;
	reg [7:0] mem [0:65535];
	integer f_writes, f_lp, f_done, f_trace, got;
	string dir;

	reg fo0 = 1'b0;
	reg [5:0] fo0_count = '0;
	reg rst_n = 1'b0;
	reg lp_n = 1'b1;
	wire phi0, nmi_n, a_dir, d_dir, rdy, halt_n, ref_n;
	wire [2:0] an;
	wire rw_n;
	wire [15:0] a;
	wire [7:0] d;
	pullup (rdy);
	pullup (halt_n);
	pullup (ref_n);

	reg [12:0] phi0_delay = '0;
	wire phi2 = phi0_delay[12];
	wire phi2_falls = phi0_delay[12] & !phi0_delay[11];

	reg cpu_drive = 1'b0, cpu_write = 1'b0;
	reg [15:0] cpu_addr = '0;
	reg [7:0] bus_data = 8'hff;
	reg bus_drive = 1'b0;
	assign a = cpu_drive ? cpu_addr : 16'hzzzz;
	assign rw_n = cpu_drive ? !cpu_write : 1'bz;
	assign d = bus_drive ? bus_data : 8'hzz;

	FxAntic dut(.IsPal(pal != 0), .CLK_OUT(), .CLK_SLOW(1'b0), .CLK(2'b00), .RST_N(rst_n), .FO0(fo0), .PHI2(phi2), .PHI0(phi0),
		.NMI_N(nmi_n), .RDY(rdy), .REF_N(ref_n), .HALT_N(halt_n), .LP_N(lp_n), .RNMI_N(1'b1), .AN(an), .RW_N(rw_n), .A(a), .D(d),
		.D_DIR(d_dir), .D_OE_N(), .A_DIR(a_dir), .A_OE_N(), .GPIO());

	// The next write and light pen change of the scenario
	integer w_cycle = -1, w_addr = 0, w_data = 0, lp_cycle = -1, lp_level = 1;
	task next_write;
		got = $fscanf(f_writes, "%d %d %d", w_cycle, w_addr, w_data);
		if (got != 3) w_cycle = -1;
	endtask
	task next_lp;
		got = $fscanf(f_lp, "%d %d", lp_cycle, lp_level);
		if (got != 2) lp_cycle = -1;
	endtask

	initial begin
		if (!$value$plusargs("dir=%s", dir)) $fatal(1, "+dir is missing");
		void'($value$plusargs("pal=%d", pal));
		void'($value$plusargs("cycles=%d", cycles));
		void'($value$plusargs("reads=%d", reads));
		$readmemh({dir, "/mem.hex"}, mem);
		f_writes = $fopen({dir, "/writes.txt"}, "r");
		f_lp = $fopen({dir, "/lp.txt"}, "r");
		f_done = $fopen({dir, "/writes_done.txt"}, "w");
		f_trace = $fopen({dir, "/ref.txt"}, "w");
		next_write();
		next_lp();
		#1 dut.anCounters.isPalR = (pal != 0); // else the first frame is always PAL
		dut.anCounters.vrtCountr = 9'd240; // to get to the vertical blank at once
	end

	integer t = 0;      // double clocks since phi2 fell
	integer cycle = -1; // -1: before the start of the trace
	integer reset_count = 0;
	reg own_antic = 1'b0, own_refresh = 1'b0, reading = 1'b0;
	reg [15:0] seen_addr = '0;
	reg [2:0] an0 = '0, an1 = '0;
	reg halt0 = 1'b1, halt1 = 1'b1;
	reg [1:0] which;

	always @(posedge clk_double) begin
		fo0_count <= (fo0_count == 47) ? 6'd0 : fo0_count + 6'd1;
		fo0 <= fo0_count < 24;
		phi0_delay <= {phi0_delay[11:0], phi0};
		t <= t + 1;

		if (phi2_falls) begin // the signals as the 6502 sees them at the end of the cycle
			t <= 0;
			if (cycle >= 0) begin
				$fwrite(f_trace, "%0d %0d %0d %s %h %b %b %b %b %s ", cycle, dut.vCntr, dut.hCntr,
					own_refresh ? "R" : own_antic ? "D" : "C", seen_addr, rdy, nmi_n, an0, an1,
					halt0 == halt1 ? (halt0 ? "1" : "0") : "?");
				if (reading) $fwrite(f_trace, "%h\n", d); else $fwrite(f_trace, "--\n");
				cycle = cycle + 1;
			end
			// The missile DMA is in the cycle that starts with hCntr=7. This is cycle 0 of a line
			else if (rst_n && dut.vCntr == 1 && dut.hCntr == 7) cycle = 0;
			if (cycle == cycles) begin
				if (w_cycle >= 0) $display("WARNING: writes left at the end");
				$fclose(f_trace);
				$fclose(f_done);
				$finish;
			end
			reset_count = reset_count + 1;
			if (reset_count == 4) rst_n <= 1'b1;
		end

		if (t == 4) begin // hold time of the last cycle is over
			cpu_drive <= 1'b0;
			cpu_write <= 1'b0;
			bus_drive <= 1'b0;
			reading = 1'b0;
		end
		if (t == 16) begin // who has the bus
			own_antic = a_dir;
			own_refresh = !ref_n;
			if (!a_dir) begin
				cpu_drive <= 1'b1;
				if (cycle >= 0 && w_cycle >= 0 && w_cycle <= cycle) begin
					cpu_write <= 1'b1;
					cpu_addr <= w_addr[15:0];
					$fwrite(f_done, "%0d %0d %0d\n", cycle, w_addr, w_data);
				end
				else if (cycle >= 0 && (reads != 0 || cycle % 5 == 0)) begin
					reading = 1'b1;
					case (reads)
						1: cpu_addr <= 16'hd40b;
						2: cpu_addr <= 16'hd40f;
						default: begin
							which = 2'((cycle / 5) % 4);
							cpu_addr <= which == 0 ? 16'hd40b : which == 1 ? 16'hd40c : which == 2 ? 16'hd40d : 16'hd40f;
						end
					endcase
				end
				else cpu_addr <= 16'h0600;
			end
			if (cycle >= 0 && lp_cycle == cycle) begin
				lp_n <= lp_level != 0;
				next_lp();
			end
		end
		if (t == 24) an0 = an;
		if (t == 72) an1 = an;
		if (t == 12) halt0 = halt_n;
		if (t == 88) halt1 = halt_n;
		if (t == 60) begin
			seen_addr = a;
			if (cpu_write) begin
				bus_data <= w_data[7:0];
				bus_drive <= 1'b1;
				next_write();
			end
			else if (own_refresh) begin
				bus_data <= 8'hff;
				bus_drive <= 1'b1;
			end
			else if (own_antic) begin
				bus_data <= mem[a];
				bus_drive <= 1'b1;
			end
			else if (!reading) begin
				bus_data <= 8'((cycle * 37 + 11) % 256);
				bus_drive <= 1'b1;
			end
		end
	end
endmodule
