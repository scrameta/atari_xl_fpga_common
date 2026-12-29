-- SDRAM for simulation, 16 bit, 4 banks. It checks what the controller does against the datasheet, and stops at
-- the first mistake: the order of the commands, all the times between them, who drives the data bus, and that
-- there are enough refreshes. Read data is only valid from tAC to tOH, and X outside it.
-- The times are the slowest of K4S561632E-75, IS42S16160J-6 and -7.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity sdram_model is
	generic (
		row_width : natural := 13;
		column_width : natural := 9;
		name : string := "sdram";
		unwritten : integer := -1;       -- what is read before it is written. -1: X
		init_file : string := "";        -- hex, one byte in each line, from address 0
		t_rcd : time := 20 ns; t_rp : time := 20 ns; t_ras : time := 45 ns; t_rc : time := 65 ns;
		t_rfc : time := 66 ns; t_rrd : time := 15 ns; t_ac : time := 5.4 ns; t_oh : time := 2.5 ns;
		check_refresh : boolean := true;
		check_init : boolean := true;   -- the times between the refreshes before the mode is set
		refresh_window : time := 1 ms;   -- in each of these there must be the refreshes that 64ms/8192 asks, but for
		refresh_late : natural := 13;    -- this many that may still be waiting
		refresh_rows : natural := 8192);
	port (
		clk, cke, cs_n, ras_n, cas_n, we_n, ldqm, udqm : in std_logic;
		ba : in std_logic_vector(1 downto 0);
		addr : in std_logic_vector(row_width-1 downto 0);
		dq : inout std_logic_vector(15 downto 0) := (others=>'Z');
		refreshes, activates, reads, writes : out natural := 0);
end sdram_model;

architecture sim of sdram_model is
	type mem_t is array(natural range <>) of integer; -- -1: not written yet
	type cycles is array(natural range <>) of std_logic_vector(17 downto 0);
begin
	process
		type mem_p is access mem_t;
		variable mem : mem_p := new mem_t(0 to 2**(row_width+column_width+2)-1);
		type bank_t is record
			open_row : integer;
			act, pre, ready_pre, autopre : time;
			ap : boolean;
		end record;
		type banks_t is array(0 to 3) of bank_t;
		constant idle : bank_t := (open_row=>-1, act=>-1 ms, pre=>-1 ms, ready_pre=>-1 ms, autopre=>-1 ms, ap=>false);
		variable bank : banks_t := (others=>idle);
		variable last_act, last_ref : time := -1 ms;
		variable cl : natural := 0;
		variable period, last_edge : time := 0 ns;
		variable cmd : std_logic_vector(2 downto 0);
		variable b, col, burst_col, burst_left, a, v : integer := 0;
		variable burst_bank, burst_row : integer := 0;
		variable burst_write : boolean := false;
		variable burst_ap : boolean := false;
		type pipe_t is array(0 to 4) of integer; -- -2: nothing. -1: X
		variable pipe : pipe_t := (others=>-2);
		variable dqm1 : std_logic_vector(1 downto 0) := "00";
		variable d : std_logic_vector(15 downto 0);
		variable n_ref, n_act, n_rd, n_wr : natural := 0;
		variable init_ref : natural := 0;
		variable window_start : time := 0 ns;
		variable window_ref : natural := 0;
		file f : text;
		variable l : line;
		variable byte : std_logic_vector(7 downto 0);

		procedure check(ok : boolean; msg : string) is
		begin
			assert ok report name & ": " & msg severity failure;
		end;
		-- an auto precharge that has started closes the bank
		procedure settle(n : natural) is
		begin
			if bank(n).ap and now >= bank(n).autopre then
				bank(n).ap := false;
				bank(n).open_row := -1;
				bank(n).pre := bank(n).autopre;
			end if;
		end;
	begin
		for i in mem'range loop mem(i) := unwritten; end loop;
		if init_file/="" then
			for i in 0 to 32767 loop mem(i) := 0; end loop;
			file_open(f, init_file, read_mode);
			a := 0;
			while not endfile(f) loop
				readline(f, l); hread(l, byte);
				if a mod 2=0 then mem(a/2) := to_integer(unsigned(byte)); else mem(a/2) := mem(a/2) + 256*to_integer(unsigned(byte)); end if;
				a := a+1;
			end loop;
			file_close(f);
		end if;
		loop
			wait until rising_edge(clk);
			period := now - last_edge; last_edge := now;
			dq <= (others=>'Z') after t_oh;

			for i in 0 to 3 loop settle(i); end loop;

			if cke='1' and cs_n='0' then
				cmd := ras_n & cas_n & we_n;
				check(not is_x(cmd), "X on the command");
				b := 0;
				if cmd/="111" then b := to_integer(unsigned(ba)); end if;
				case cmd is
				when "011" => -- activate
					check(cl/=0, "activate before the mode is set");
					check(bank(b).open_row=-1, "activate of an open bank");
					check(now-bank(b).pre >= t_rp, "tRP");
					check(now-bank(b).act >= t_rc, "tRC");
					check(now-last_act >= t_rrd, "tRRD");
					check(now-last_ref >= t_rfc, "tRFC");
					bank(b).open_row := to_integer(unsigned(addr));
					bank(b).act := now; last_act := now; n_act := n_act+1;
				when "101" | "100" => -- read, write
					check(bank(b).open_row/=-1 and not bank(b).ap, "read or write of a closed bank");
					check(now-bank(b).act >= t_rcd, "tRCD");
					check(not (burst_left>0 and burst_ap), "a burst with auto precharge was interrupted");
					burst_bank := b; burst_row := bank(b).open_row; burst_left := 2;
					burst_col := to_integer(unsigned(addr(column_width-1 downto 0)));
					burst_write := cmd="100"; burst_ap := addr(10)='1';
					if burst_write then
						n_wr := n_wr+1;
						for i in 0 to 4 loop check(pipe(i)=-2, "write while read data is on its way"); end loop;
						bank(b).ready_pre := now + 3*period;
						pipe := (others=>-2);
					else
						n_rd := n_rd+1;
						bank(b).ready_pre := now + 2*period;
					end if;
				when "010" => -- precharge
					for i in 0 to 3 loop
						if (i=b or addr(10)='1') and bank(i).open_row/=-1 then
							check(not bank(i).ap, "precharge during auto precharge");
							check(now-bank(i).act >= t_ras, "tRAS");
							check(now >= bank(i).ready_pre - 1 ps, "tRDL, or precharge too soon after a read");
							bank(i).open_row := -1; bank(i).pre := now;
						end if;
					end loop;
				when "001" => -- refresh
					for i in 0 to 3 loop
						check(bank(i).open_row=-1, "refresh with an open bank");
						check(now-bank(i).pre >= t_rp, "tRP before refresh");
						check(now-bank(i).act >= t_rc, "tRC before refresh");
					end loop;
					check(now-last_ref >= t_rfc or (cl=0 and not check_init), "tRFC between refreshes");
					last_ref := now; n_ref := n_ref+1; init_ref := init_ref+1; window_ref := window_ref+1;
				when "000" => -- mode
					check(init_ref>=2, "mode set before 2 refreshes");
					check(now-last_ref >= t_rfc or not check_init, "tRFC before mode");
					check(addr(2 downto 0)="001" and addr(3)='0', "only a sequential burst of 2 is modelled");
					cl := to_integer(unsigned(addr(6 downto 4)));
					check(cl=3 and period>=7.5 ns, "only cas latency 3, up to 133MHz");
					window_start := now; window_ref := 0;
				when "110" => check(false, "burst stop is not modelled");
				when others => null;
				end case;
			end if;

			-- data
			for i in 0 to 3 loop pipe(i) := pipe(i+1); end loop;
			pipe(4) := -2;
			if burst_left>0 then
				col := burst_col/2*2 + (burst_col + (2-burst_left)) mod 2;
				a := (burst_bank*2**row_width + burst_row)*2**column_width + col;
				if burst_write then
					d := dq;
					v := mem(a);
					if v=-1 then v := 0; end if;
					if ldqm='0' then check(not is_x(d(7 downto 0)), "X written, low byte"); v := (v/256)*256 + to_integer(unsigned(d(7 downto 0))); end if;
					if udqm='0' then check(not is_x(d(15 downto 8)), "X written, high byte"); v := (v mod 256) + 256*to_integer(unsigned(d(15 downto 8))); end if;
					mem(a) := v;
				else
					pipe(cl-1) := mem(a);
				end if;
				burst_left := burst_left-1;
				if burst_left=0 and burst_ap then
					bank(burst_bank).ap := true;
					bank(burst_bank).autopre := now + period;
					if burst_write then bank(burst_bank).autopre := now + 2*period; end if;
					if bank(burst_bank).autopre < bank(burst_bank).act + t_ras then
						bank(burst_bank).autopre := bank(burst_bank).act + t_ras;
					end if;
				end if;
			end if;
			-- pipe(0) is what the controller takes at the next edge: driven tAC after this one, held tOH after the next
			if pipe(0)/=-2 then
				d := (others=>'X');
				if pipe(0)>=0 then d := std_logic_vector(to_unsigned(pipe(0),16)); end if;
				if dqm1(0)='1' then d(7 downto 0) := (others=>'Z'); end if;
				if dqm1(1)='1' then d(15 downto 8) := (others=>'Z'); end if;
				dq <= (others=>'X') after t_oh, d after t_ac;
			end if;
			dqm1 := udqm & ldqm;

			-- refresh rate
			if cl/=0 and now-window_start>=refresh_window then
				if check_refresh then
					check(window_ref >= (refresh_window*refresh_rows)/64 ms - refresh_late, "too few refreshes");
				end if;
				window_start := now; window_ref := 0;
			end if;
			refreshes <= n_ref; activates <= n_act; reads <= n_rd; writes <= n_wr;
		end loop;
	end process;
end sim;
