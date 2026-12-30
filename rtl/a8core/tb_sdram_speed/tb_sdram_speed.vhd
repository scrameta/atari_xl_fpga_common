-- How fast the 6502 runs in turbo, with the core's own cpu, shared_enable, antic and address_decoder, and RAM in:
--   memory=0: block RAM. 1: SDRAM with sdram_statemachine. 2: SDRAM with sdram_cache and sdram_multiport
-- load=1 adds what VBXE and samples may want from sdram_multiport: a 16 byte burst each 21 clocks for the picture,
-- a blitter that reads or writes one word at a time as fast as it can, and a sample byte each 16 clocks.
-- load=2 is the same, but the blitter reads in the bank of the 6502, always from another row than the 6502 uses.
-- With normal=1 the 6502 is at normal speed and the screen is on, with the widest playfield and player missile
-- DMA. Then every access of the 6502 and antic goes into a file, with the Atari cycle in which it was complete, the
-- address and the data. It must be the same for each kind of memory. run.sh compares them.
-- One Atari cycle is 32 clocks, so the speed is 32 times the 6502 cycles for each clock.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;
use work.sdram_pkg.all;

entity tb_sdram_speed is
	generic (memory : natural := 2; size_bits : natural := 13; load : natural := 0; fast_command : natural := 1;
		registered : natural := 0;       -- of sdram_cache
		used_ports : positive := 4;      -- of sdram_multiport. load needs all 4
		normal : natural := 0; cycles_wanted : natural := 36000; trace : string := "trace");
end tb_sdram_speed;

architecture sim of tb_sdram_speed is
	type mem_t is array(natural range <>) of std_logic_vector(7 downto 0);
	impure function init return mem_t is
		file f : text open read_mode is "speed.hex";
		variable l : line;
		variable m : mem_t(0 to 65535) := (others=>x"00");
		variable a : natural := 0;
	begin
		while not endfile(f) loop readline(f,l); hread(l,m(a)); a := a+1; end loop;
		return m;
	end;
	-- LDA #$3F, STA DMACTL, LDA #$C0, STA DLISTL, LDA #$1F, STA DLISTH, SEI, CLD, JMP $2000
	constant boot : mem_t := (x"A9",x"3F",x"8D",x"00",x"D4",x"A9",x"C0",x"8D",x"02",x"D4",x"A9",x"1F",x"8D",x"03",x"D4",
		x"78",x"D8",x"4C",x"00",x"20");
	constant half : time := 4.348 ns;
	constant out_delay : time := 3 ns;
	function in_block_ram return natural is begin if memory=0 then return 65536; end if; return 0; end;
	function select_width(old, new_width : natural) return natural is begin if memory=1 then return old; end if; return new_width; end;
	constant row_width : natural := select_width(12,13);
	constant column_width : natural := select_width(8,9);
	-- sdram_statemachine leaves 2 clocks, 17.4ns, between the end of a write and the next activate or refresh
	function select_rp return time is begin if memory=1 then return 17 ns; end if; return 20 ns; end;
	constant t_rp : time := select_rp;
	signal clk_sdram, clk, dram_clk, reset_n, core_reset_n, ready : std_logic := '0';
	signal sdram_request, sdram_complete, sdram_write, sdram_read, refresh, w8, w16, w32 : std_logic := '0';
	signal sdram_addr : std_logic_vector(22 downto 0);
	signal sdram_do, write_data : std_logic_vector(31 downto 0) := (others=>'0');
	signal ram_request, ram_complete, ram_read_reg, ram_write : std_logic := '0';
	signal ram_addr : std_logic_vector(18 downto 0);
	signal ram_do : std_logic_vector(15 downto 0) := (others=>'0');
	signal rom_request, rom_complete : std_logic := '0';
	signal rom_addr : std_logic_vector(21 downto 0);
	signal rom_do : std_logic_vector(7 downto 0) := (others=>'0');
	signal cpu_ready, cpu_enable, cpu_reset, cpu_fetch, cpu_write_n, antic_ready, antic_enable, antic_rdy, antic_fetch : std_logic;
	signal cpu_addr, antic_addr : std_logic_vector(15 downto 0);
	signal bus_addr : std_logic_vector(15 downto 0);
	signal antic_write : std_logic;
	signal throttle : std_logic_vector(5 downto 0);
	signal cpu_do : std_logic_vector(7 downto 0);
	signal memory_data : std_logic_vector(31 downto 0);
	signal c_addr, m_addr : std_logic_vector(row_width-1 downto 0);
	signal c_ctl, m_ctl : std_logic_vector(8 downto 0) := (others=>'0');
	signal dq : std_logic_vector(15 downto 0);
	signal req : sdram_request_array(0 to 3) := (others=>sdram_request_none);
	signal rsp : sdram_response_array(0 to 3);
	signal moved, refreshes : natural := 0;
begin
	process begin
		wait for half; clk_sdram <= '1'; clk <= not clk;
		wait for half; clk_sdram <= '0';
	end process;
	dram_clk <= transport not clk_sdram after out_delay;
	m_ctl <= transport c_ctl after out_delay;
	m_addr <= transport c_addr after out_delay;
	reset_n <= '1' after 100 ns;

	enables : entity work.shared_enable
	generic map (cycle_length=>32)
	port map (CLK=>clk, RESET_N=>core_reset_n, ANTIC_REFRESH=>refresh, MEMORY_READY_CPU=>cpu_ready, MEMORY_READY_ANTIC=>antic_ready,
		PAUSE_6502=>'0', THROTTLE_COUNT_6502=>throttle, ANTIC_ENABLE_179=>antic_enable, oldcpu_enable=>open, CPU_ENABLE_OUT=>cpu_enable);

	throttle <= "000001" when normal=1 else "100000";
	cpu_reset <= not core_reset_n;
	cpu6502 : entity work.cpu
	port map (CLK=>clk, RESET=>cpu_reset, ENABLE=>core_reset_n, IRQ_n=>'1', NMI_n=>'1', MEMORY_READY=>cpu_ready, THROTTLE=>cpu_enable,
		RDY=>antic_rdy, DI=>memory_data(7 downto 0), R_W_n=>cpu_write_n, CPU_FETCH=>cpu_fetch, A=>cpu_addr, DO=>cpu_do);

	-- for its refresh cycles, which stop the 6502, and with normal=1 the screen
	antic1 : entity work.antic
	generic map (cycle_length=>32)
	port map (CLK=>clk, WR_EN=>antic_write, RESET_N=>core_reset_n, RNMI_N=>'1', MEMORY_READY_ANTIC=>antic_ready, MEMORY_READY_CPU=>cpu_ready,
		ANTIC_ENABLE_179=>antic_enable, PAL=>'0', lightpen=>'1', ADDR=>bus_addr(3 downto 0), CPU_DATA_IN=>write_data(7 downto 0), MEMORY_DATA_IN=>memory_data(7 downto 0),
		ANTIC_READY=>antic_rdy, dma_fetch_out=>antic_fetch, refresh_out=>refresh, dma_address_out=>antic_addr);

	decoder : entity work.address_decoder
	generic map (internal_ram=>in_block_ram)
	port map (CLK=>clk, reset_n=>core_reset_n,
		CPU_ADDR=>cpu_addr, CPU_FETCH=>cpu_fetch, CPU_WRITE_N=>cpu_write_n, CPU_WRITE_DATA=>cpu_do,
		ANTIC_ADDR=>antic_addr, ANTIC_FETCH=>antic_fetch,
		DMA_ADDR=>x"000000", DMA_FETCH=>'0', DMA_READ_ENABLE=>'0', DMA_32BIT_WRITE_ENABLE=>'0', DMA_16BIT_WRITE_ENABLE=>'0',
		DMA_8BIT_WRITE_ENABLE=>'0', DMA_WRITE_DATA=>x"00000000",
		ROM_DATA=>rom_do, GTIA_DATA=>x"00", CACHE_GTIA_DATA=>x"00", POKEY_DATA=>x"00", CACHE_POKEY_DATA=>x"00",
		ANTIC_DATA=>x"00", CACHE_ANTIC_DATA=>x"00", PIA_DATA=>x"00", RAM_DATA=>ram_do, PBI_DATA=>x"00", PBI_TAKEOVER=>'0',
		RAM_REQUEST_COMPLETE=>ram_complete, ROM_REQUEST_COMPLETE=>rom_complete, PBI_REQUEST_COMPLETE=>'1', POKEY_REQUEST_COMPLETE=>'1',
		PORTB=>x"FF", rom_in_ram=>'0', cart_select=>"000000", ram_select=>"000", CART_RD5=>'0', PBI_MPD_N=>'1',
		MEMORY_DATA=>memory_data, MEMORY_READY_ANTIC=>antic_ready, MEMORY_READY_CPU=>cpu_ready,
		ANTIC_WR_ENABLE=>antic_write, PBI_ADDR=>bus_addr, RAM_WR_ENABLE=>ram_write, ROM_ADDR=>rom_addr, RAM_ADDR=>ram_addr, RAM_REQUEST=>ram_request, ROM_REQUEST=>rom_request,
		WIDTH_8bit_ACCESS=>w8, WIDTH_16bit_ACCESS=>w16, WIDTH_32bit_ACCESS=>w32,
		SDRAM_ADDR=>sdram_addr, SDRAM_READ_EN=>sdram_read, SDRAM_WRITE_EN=>sdram_write, SDRAM_REQUEST=>sdram_request,
		SDRAM_REQUEST_COMPLETE=>sdram_complete, SDRAM_DATA=>sdram_do, WRITE_DATA=>write_data,
		freezer_enable=>'0', freezer_activate=>'0');

	-- as internalromram: reads one clock, writes at once
	ram_complete <= ram_write or ram_read_reg;
	process(clk)
		variable ram : mem_t(0 to 65535) := init;
		variable a : integer;
	begin
		if rising_edge(clk) then
			ram_read_reg <= ram_request and not ram_write;
			rom_complete <= rom_request;
			if ram_request='1' then
				a := to_integer(unsigned(ram_addr(15 downto 0)));
				ram_do(7 downto 0) <= ram(a);
				if ram_write='1' then ram(a) := write_data(7 downto 0); end if;
			end if;
			if rom_request='1' then
				a := to_integer(unsigned(rom_addr(13 downto 0)))-16#2000#; -- $E000
				rom_do <= x"00";
				if a>=0 and a<boot'length then rom_do <= boot(a); end if;
				if a=1 and normal=0 then rom_do <= x"00"; end if;
				if a=16#1FFD# then rom_do <= x"E0"; end if; -- reset vector $E000
			end if;
		end if;
	end process;

	block_ram : if memory=0 generate ready <= reset_n; end generate;

	sdram : if memory>0 generate
		model : entity work.sdram_model
		generic map (row_width=>row_width, column_width=>column_width, init_file=>"speed.hex", check_refresh=>true, check_init=>memory=2, t_rp=>t_rp)
		port map (clk=>dram_clk, cke=>m_ctl(2), cs_n=>m_ctl(3), ras_n=>m_ctl(4), cas_n=>m_ctl(5), we_n=>m_ctl(6), ldqm=>m_ctl(7), udqm=>m_ctl(8),
			ba=>m_ctl(1 downto 0), addr=>m_addr, dq=>dq, refreshes=>refreshes);
	end generate;

	old : if memory=1 generate
		dut : entity work.sdram_statemachine
		port map (CLK_SYSTEM=>clk, CLK_SDRAM=>clk_sdram, RESET_N=>reset_n, DATA_IN=>write_data, ADDRESS_IN=>sdram_addr,
			READ_EN=>sdram_read, WRITE_EN=>sdram_write, REQUEST=>sdram_request, BYTE_ACCESS=>w8, WORD_ACCESS=>w16, LONGWORD_ACCESS=>w32,
			REFRESH=>refresh, COMPLETE=>sdram_complete, DATA_OUT=>sdram_do,
			SDRAM_ADDR=>c_addr, SDRAM_DQ=>dq, SDRAM_BA0=>c_ctl(0), SDRAM_BA1=>c_ctl(1), SDRAM_CKE=>c_ctl(2), SDRAM_CS_N=>c_ctl(3),
			SDRAM_RAS_N=>c_ctl(4), SDRAM_CAS_N=>c_ctl(5), SDRAM_WE_N=>c_ctl(6), SDRAM_ldqm=>c_ctl(7), SDRAM_udqm=>c_ctl(8), reset_client_n=>ready);
	end generate;

	new_one : if memory=2 generate
		cache : entity work.sdram_cache
		generic map (size_bits=>size_bits, registered=>registered)
		port map (CLK=>clk, RESET_N=>reset_n, DATA_IN=>write_data, ADDRESS_IN=>sdram_addr,
			READ_EN=>sdram_read, WRITE_EN=>sdram_write, REQUEST=>sdram_request, BYTE_ACCESS=>w8, WORD_ACCESS=>w16, LONGWORD_ACCESS=>w32,
			COMPLETE=>sdram_complete, DATA_OUT=>sdram_do, REQ=>req(0), RSP=>rsp(0));
		dut : entity work.sdram_multiport
		generic map (ports=>used_ports, fast_command=>fast_command, t_powerup_us=>2)
		port map (CLK_SYSTEM=>clk, CLK_SDRAM=>clk_sdram, RESET_N=>reset_n, REQ=>req(0 to used_ports-1), RSP=>rsp(0 to used_ports-1), REFRESH=>refresh, READY=>ready,
			SDRAM_ADDR=>c_addr, SDRAM_DQ=>dq, SDRAM_BA0=>c_ctl(0), SDRAM_BA1=>c_ctl(1), SDRAM_CKE=>c_ctl(2), SDRAM_CS_N=>c_ctl(3),
			SDRAM_RAS_N=>c_ctl(4), SDRAM_CAS_N=>c_ctl(5), SDRAM_WE_N=>c_ctl(6), SDRAM_ldqm=>c_ctl(7), SDRAM_udqm=>c_ctl(8));

		others_g : if load>0 generate
			process(clk)
				variable n, w, s : natural := 0;
			begin
				if rising_edge(clk) and ready='1' then
					n := n+1;
					-- picture, bank 2
					if rsp(1).ready='1' then req(1).valid <= '0'; end if;
					if n mod 21=0 then
						req(1).valid <= '1'; req(1).len <= "011";
						req(1).addr <= "10" & std_logic_vector(to_unsigned((n/21)*4,21));
					end if;
					-- samples, bank 1
					if rsp(2).ready='1' then req(2).valid <= '0'; end if;
					if n mod 16=0 then
						s := (s+1) mod 4;
						req(2).valid <= '1'; req(2).addr <= "01" & std_logic_vector(to_unsigned(s*4096+n/64,21));
					end if;
					-- blitter: source bank 3, destination bank 2
					req(3).valid <= '1';
					if rsp(3).ready='1' and req(3).valid='1' then
						w := w+1;
						if w mod 2=0 then
							req(3).addr <= "11" & std_logic_vector(to_unsigned(w/2*4,21)); req(3).write <= '0';
							if load=2 then req(3).addr <= "00" & std_logic_vector(to_unsigned(65536+w*300,21)); end if;
						else
							req(3).addr <= "10" & std_logic_vector(to_unsigned(65536+w/2*4,21)); req(3).write <= '1'; req(3).be <= "0100";
						end if;
						moved <= moved+1;
					end if;
				end if;
			end process;
		end generate;
	end generate;

	core_reset_n <= reset_n and ready;

	-- sdram_statemachine may only refresh in antic's refresh cycles, and must be done by their end
	old_refresh : if memory=1 generate
		process(clk_sdram)
			constant t_rfc_clocks : natural := 9; -- from the command until the state is idle again
			variable clocks, busy, latest, n : natural := 0;
			variable outside, over, held, most, here : natural := 0;
			variable is_refresh, done : boolean := false;
		begin
			if rising_edge(clk_sdram) and core_reset_n='1' then
				is_refresh := c_ctl(3)='0' and c_ctl(4)='0' and c_ctl(5)='0' and c_ctl(6)='1';
				if refresh='1' then clocks := clocks+1; else clocks := 0; here := 0; end if;
				if busy>0 then
					busy := busy-1;
					if refresh='0' then over := over+1; end if;
					if sdram_request='1' then held := held+1; end if;
				end if;
				if is_refresh then
					n := n+1; busy := t_rfc_clocks; here := here+1;
					if refresh='0' then outside := outside+1; end if;
					if clocks>latest then latest := clocks; end if;
					if here>most then most := here; end if;
				end if;
			end if;
			if now>20 ms and not done then
				done := true;
				report "refreshes in 20ms: " & integer'image(n) & " (2560 needed), outside antic's cycle " & integer'image(outside)
					& ", clocks past its end " & integer'image(over) & ", requests while refreshing " & integer'image(held)
					& ", latest start " & integer'image(latest) & " of 64, most in a cycle " & integer'image(most);
				assert outside=0 and over=0 report "a refresh outside antic's refresh cycle" severity failure;
				assert n>=2560 report "too few refreshes" severity failure;
			end if;
		end process;
	end generate;

	normal_on : if normal=1 generate
		process(clk)
			file f : text;
			variable l : line;
			variable cycle, clocks, longest, late, antic_cycles, cpu_cycles, antic_refreshes : natural := 0;
			variable last_refresh : std_logic := '0';
			variable opened : boolean := false;
		begin
			if rising_edge(clk) and core_reset_n='1' then
				if not opened then file_open(f,trace,write_mode); opened := true; end if;
				clocks := clocks+1;
				if refresh='1' and last_refresh='0' then antic_refreshes := antic_refreshes+1; end if;
				last_refresh := refresh;
				if cpu_ready='1' or antic_ready='1' then
					write(l,cycle); 
					if antic_ready='1' then write(l,string'(" antic ")); antic_cycles := antic_cycles+1;
					else write(l,string'(" 6502 ")); cpu_cycles := cpu_cycles+1; end if;
					hwrite(l,bus_addr);
					if antic_ready='0' and cpu_write_n='0' then write(l,string'(" write ")); hwrite(l,write_data(7 downto 0));
					else write(l,string'(" ")); hwrite(l,memory_data(7 downto 0)); end if;
					writeline(f,l);
					if clocks>longest and cycle>10 then longest := clocks; end if;
				end if;
				-- it is on one clock before the start of a cycle
				if antic_enable='1' then
					cycle := cycle+1; clocks := 0;
					if cycle=cycles_wanted then
						file_close(f);
						report "normal speed: " & integer'image(cpu_cycles) & " 6502 and " & integer'image(antic_cycles)
							& " antic accesses in " & integer'image(cycle) & " cycles, the latest was complete in clock "
							& integer'image(longest) & " of 32. " & integer'image(refreshes) & " SDRAM refreshes, in "
							& integer'image(antic_refreshes) & " antic refresh cycles";
						finish;
					end if;
				end if;
			end if;
		end process;
	end generate;

	process(clk)
		variable clocks, cycles, c0, y0, c1, y1, m0, r0 : natural := 0;
		variable t0 : time := 0 ns;
		variable request, write_now : std_logic;
		variable a : natural;
		variable d : std_logic_vector(7 downto 0);
		variable results : mem_t(0 to 7) := (others=>x"00");
		procedure speed(name : string; c, y : natural) is
		begin
			report name & ": " & integer'image(320*y/c/10) & "." & integer'image((320*y/c) mod 10) & "x, " & integer'image(y) & " cycles";
		end;
	begin
		if rising_edge(clk) and core_reset_n='1' then
			clocks := clocks+1;
			if cpu_ready='1' then cycles := cycles+1; end if;
			assert clocks<20000000 report "the program doesn't end" severity failure;
			if (ram_request='1' and ram_write='1') or (sdram_request='1' and sdram_write='1') then
				a := to_integer(unsigned(sdram_addr(15 downto 0)));
				if ram_request='1' then a := to_integer(unsigned(ram_addr(15 downto 0))); end if;
				d := write_data(7 downto 0);
				if a>=16#602# and a<16#60A# then results(a-16#602#) := d; end if;
				if a=16#600# then
					case d is
						when x"01" => report "started after " & integer'image(clocks) & " clocks"; c0 := clocks; y0 := cycles; m0 := moved; r0 := refreshes; t0 := now;
						when x"02" => speed("sieve", clocks-c1, cycles-y1);
						when x"03" => speed("fill and copy", clocks-c1, cycles-y1);
						when x"04" => speed("sort and text", clocks-c1, cycles-y1);
							speed("all", clocks-c0, cycles-y0);
							report "results " & to_hstring(results(0)&results(1)&results(2)&results(3)&results(4)&results(5)&results(6)&results(7))
								& ", blitter " & integer'image((moved-m0)*3200/(clocks-c0)) & " accesses each 100 Atari cycles, "
								& integer'image((refreshes-r0)*1000/((now-t0)/1 us)) & " refreshes each ms (8192 in 64ms is 128)";
							finish;
						when others => null;
					end case;
					c1 := clocks; y1 := cycles;
				end if;
			end if;
		end if;
	end process;
end sim;
