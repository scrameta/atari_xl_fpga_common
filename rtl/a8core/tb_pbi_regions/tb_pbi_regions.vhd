-- The whole core with pbi6502 and a model of a cartridge and a PBI device with old, slow memory, running program.s.
--   regions=0: today's way, each access is a cycle on the bus. Only for 1x
--   regions=1: only the cartridge's and PBI's areas are. With VBXE or faster than 1x
-- The memory takes 1 to latency clocks, pseudo random, so faster than 1x the 6502 is often still busy when ANTIC starts.
-- Checked: the results of the program, that ANTIC has each byte before its next cycle and the right one from the cartridge,
-- that a write is on the bus once, that nobody else drives the bus. The picture's checksum is for run.sh to compare.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.tb_watch.all;

entity tb_pbi_regions is
	generic (turbo : positive := 1; regions : natural := 1; vbxe : natural := 1; latency : positive := 14; access_ns : positive := 300);
end tb_pbi_regions;

architecture sim of tb_pbi_regions is
	type mem_t is array(natural range <>) of std_logic_vector(7 downto 0);
	impure function load(name : string; size : positive) return mem_t is
		type file_t is file of character;
		file f : file_t open read_mode is name;
		variable c : character;
		variable m : mem_t(0 to size-1);
	begin
		for i in m'range loop read(f,c); m(i) := std_logic_vector(to_unsigned(character'pos(c),8)); end loop;
		return m;
	end;
	constant rom : mem_t(0 to 16383) := load("program.bin",16384);
	constant cart : mem_t(0 to 8191) := load("cart.bin",8192);

	signal clk, reset_n : std_logic := '0';
	signal speed : std_logic_vector(5 downto 0);
	signal regions_s, vbxe_s : std_logic;

	signal sdram_request, sdram_write, ram_request, ram_write, mem_request, mem_write, mem_complete : std_logic := '0';
	signal sdram_addr, mem_addr : std_logic_vector(22 downto 0);
	signal ram_addr : std_logic_vector(18 downto 0);
	signal mem_do : std_logic_vector(31 downto 0) := (others=>'0');
	signal rom_request, rom_complete : std_logic := '0';
	signal rom_addr : std_logic_vector(21 downto 0);
	signal rom_do : std_logic_vector(7 downto 0) := (others=>'0');
	signal write_data : std_logic_vector(31 downto 0);
	signal vs, hs, blank : std_logic;
	signal r, g, b : std_logic_vector(7 downto 0);

	signal enable_179_early, refresh, pbi_request, pbi_write, takeover, pbi_release, window, bus_8000, bus_a000, bus_d800, complete, mpd_n_core : std_logic;
	signal pbi_addr : std_logic_vector(15 downto 0);
	signal portb : std_logic_vector(7 downto 0);
	signal pbi_do : std_logic_vector(7 downto 0);
	signal snoop : std_logic_vector(31 downto 0);
	signal snoop_ready : std_logic;

	-- the bus
	signal phi2, a_oe, d_oe, w_n, s4_n, s5_n, cctl_n, refresh_oe : std_logic;
	signal a : std_logic_vector(15 downto 0);
	signal d_core, d_bus : std_logic_vector(7 downto 0);
	signal bus_a : std_logic_vector(15 downto 0);
	signal rd5, mpd_n : std_logic := '1';
	signal extsel_n, ref_n : std_logic := '1';
	signal cart_on, device_on : std_logic := '0';
	signal cart_bank : unsigned(3 downto 0) := "0000";
	signal d_device, d_now, d_slow : std_logic_vector(7 downto 0) := (others=>'Z');
	signal selected : std_logic;
	signal device_ram : mem_t(0 to 255) := (others=>x"00");
	signal d1_writes : unsigned(7 downto 0) := (others=>'0');


	type results_t is array(0 to 31) of std_logic_vector(7 downto 0);
	signal results : results_t := (others=>x"00");
	signal slowest, from_cart : natural := 0;
	signal picture : unsigned(31 downto 0) := (others=>'0');
	signal failed : boolean := false;

	function cart_byte(bank : unsigned(3 downto 0); offset : std_logic_vector(12 downto 0)) return std_logic_vector is
	begin
		return cart(to_integer(unsigned(offset))) xor std_logic_vector(bank&bank);
	end;
begin
	clk <= not clk after 8.696 ns;
	reset_n <= '1' after 200 ns;
	speed <= std_logic_vector(to_unsigned(turbo,6));
	regions_s <= '1' when regions=1 else '0';
	vbxe_s <= '1' when vbxe=1 else '0';

	core : entity work.atari800core
	generic map (cycle_length=>32, stereo=>0, enable_vbxe=>1, vbxe_split_memory=>0)
	port map (
		CLK=>clk, RESET_N=>reset_n,
		VIDEO_VS=>vs, VIDEO_HS=>hs, VIDEO_R=>r, VIDEO_G=>g, VIDEO_B=>b, VIDEO_BLANK=>blank,
		SIO_AUDIO=>x"00", CA1_IN=>'1', CB1_IN=>'1', CA2_IN=>'1', CB2_IN=>'1', PORTA_IN=>x"FF", PORTB_IN=>x"FF", PORTB_OUT=>portb,
		KEYBOARD_RESPONSE=>"11", POT_IN=>x"00", ANTIC_REFRESH=>refresh,
		ENABLE_179_EARLY=>enable_179_early, PBI_ADDR=>pbi_addr, PBI_WRITE_ENABLE=>pbi_write, PBI_SNOOP_DATA=>snoop, PBI_SNOOP_READY=>snoop_ready,
		PBI_WRITE_DATA=>write_data, PBI_ROM_DO=>pbi_do, PBI_REQUEST=>pbi_request, PBI_TAKEOVER=>takeover, PBI_RELEASE=>pbi_release,
		PBI_REGIONS=>regions_s, PBI_WINDOW=>window, PBI_BUS_8000=>bus_8000, PBI_BUS_A000=>bus_a000, PBI_BUS_D800=>bus_d800,
		PBI_REQUEST_COMPLETE=>complete, PBI_DISABLE=>'0',
		CART_RD5=>rd5, PBI_MPD_N=>mpd_n_core, SIO_RXD=>'1',
		CONSOL_OPTION=>'0', CONSOL_SELECT=>'0', CONSOL_START=>'0', GTIA_TRIG=>"1111", ANTIC_LIGHTPEN=>'1',
		SDRAM_REQUEST=>sdram_request, SDRAM_REQUEST_COMPLETE=>mem_complete, SDRAM_WRITE_ENABLE=>sdram_write, SDRAM_ADDR=>sdram_addr, SDRAM_DO=>mem_do,
		RAM_ADDR=>ram_addr, RAM_DO=>mem_do(15 downto 0), RAM_REQUEST=>ram_request, RAM_REQUEST_COMPLETE=>mem_complete, RAM_WRITE_ENABLE=>ram_write,
		ROM_ADDR=>rom_addr, ROM_DO=>rom_do, ROM_REQUEST=>rom_request, ROM_REQUEST_COMPLETE=>rom_complete,
		DMA_FETCH=>'0', DMA_READ_ENABLE=>'0', DMA_32BIT_WRITE_ENABLE=>'0', DMA_16BIT_WRITE_ENABLE=>'0', DMA_8BIT_WRITE_ENABLE=>'0',
		DMA_ADDR=>x"000000", DMA_WRITE_DATA=>x"00000000",
		VBXE_SWITCH=>vbxe_s,
		vbxe_vram_data_in=>x"00", vbxe_vram_request_complete=>'1',
		vbxe_memac_data_in=>x"00", vbxe_memac_request_complete=>'1',
		vbxe_blitter_data_in=>x"00", vbxe_blitter_request_complete=>'1',
		RAM_SELECT=>"000", CART_EMULATION_SELECT=>"000000", PAL=>'0', ROM_IN_RAM=>'0', THROTTLE_COUNT_6502=>speed, HALT=>'0',
		TURBO_VBLANK_ONLY=>'0', freezer_enable=>'0', freezer_activate=>'0', ATARI800MODE=>'0'
	);

	adaptor : entity work.pbi6502
	port map (
		CLK=>clk, RESET_N=>reset_n, ENABLE_179_EARLY=>enable_179_early,
		REQUEST=>pbi_request, ADDR_IN=>pbi_addr, DATA_IN=>write_data(7 downto 0), WRITE_IN=>pbi_write, PORTB=>portb, DISABLE=>'0', REGIONS=>regions_s,
		ANTIC_REFRESH=>refresh, SNOOP_DATA_IN=>snoop(7 downto 0), SNOOP_DATA_READY=>snoop_ready,
		TAKEOVER=>takeover, RELEASE_CYCLE=>pbi_release, WINDOW=>window, BUS_8000=>bus_8000, BUS_A000=>bus_a000, BUS_D800=>bus_d800,
		EXTERNAL_ACCESS=>open, DATA_OUT=>pbi_do, COMPLETE=>complete, MPD_N=>mpd_n_core, DEBUG=>open, DEBUG_READY=>open,
		BUS_DATA_IN=>d_bus, BUS_PHI1=>open, BUS_PHI2=>phi2, BUS_ADDR_OUT=>a, BUS_ADDR_OE=>a_oe, BUS_DATA_OUT=>d_core, BUS_DATA_OE=>d_oe,
		BUS_WRITE_N=>w_n, BUS_S4_N=>s4_n, BUS_S5_N=>s5_n, BUS_CCTL_N=>cctl_n, BUS_D1XX_N=>open, BUS_REFRESH_OE=>refresh_oe, BUS_CONTROL_OE=>open,
		BUS_CASINH_N=>open, BUS_CASINH_OE=>open, BUS_CAS_N=>open, BUS_RAS_N=>open,
		BUS_RD4=>'0', BUS_RD5=>rd5, PBI_MPD_N=>mpd_n, PBI_REF_N=>ref_n, PBI_EXTSEL_N=>extsel_n
	);

	-- the core's memory
	process(clk)
	begin
		if rising_edge(clk) then
			rom_complete <= rom_request;
			if rom_request='1' then rom_do <= rom(to_integer(unsigned(rom_addr(13 downto 0)))); end if;
		end if;
	end process;

	mem_request <= sdram_request or ram_request;
	mem_write <= sdram_write when sdram_request='1' else ram_write;
	mem_addr <= "0000"&ram_addr when ram_request='1' else sdram_addr;
	process(clk)
		variable ram : mem_t(0 to 65535) := (others=>x"00");
		variable i : integer;
		variable n : natural := 0;
		variable lfsr : unsigned(15 downto 0) := x"ACE1";
	begin
		if rising_edge(clk) then
			mem_complete <= '0';
			lfsr := lfsr(14 downto 0)&(lfsr(15) xor lfsr(13) xor lfsr(12) xor lfsr(10));
			if n>0 then
				n := n-1;
				if n=0 then mem_complete <= '1'; mem_do(7 downto 0) <= ram(i); end if;
			end if;
			if mem_request='1' then
				i := to_integer(unsigned(mem_addr(15 downto 0)));
				if mem_write='1' then
					ram(i) := write_data(7 downto 0);
					if i>=16#600# and i<16#620# then results(i-16#600#) <= write_data(7 downto 0); end if;
				end if;
				n := to_integer(lfsr(7 downto 0)) mod latency;
				if n=0 then mem_complete <= '1'; mem_do(7 downto 0) <= ram(i); end if;
			end if;
		end if;
	end process;

	-- the bus
	bus_a <= a when a_oe='1' else x"0000";
	ref_n <= '0' when refresh_oe='1' else 'H';
	d_bus <= d_core when d_oe='1' else (others=>'Z');
	d_bus <= d_device;
	d_bus <= (others=>'H');

	-- what the bus has at this address: the cartridge, the PBI device's registers, RAM and ROM, and something at $4000.
	-- Right access_ns after the address, and only driven while phi2 is high
	selected <= '1' when a_oe='1' and ref_n/='0' and (s5_n='0' or bus_a(15 downto 12)=x"4" or bus_a(15 downto 8)=x"D1" or bus_a(15 downto 8)=x"D6"
		or (bus_a(15 downto 11)="11011" and device_on='1')) else '0';
	process(all)
	begin
		d_now <= x"44";
		if s5_n='0' then d_now <= cart_byte(cart_bank,bus_a(12 downto 0));
		elsif bus_a(15 downto 8)=x"D6" then d_now <= device_ram(to_integer(unsigned(bus_a(7 downto 0))));
		elsif bus_a=x"D100" then d_now <= std_logic_vector(d1_writes);
		elsif bus_a(15 downto 8)=x"D1" then d_now <= x"C7";
		elsif bus_a=x"DFFF" then d_now <= x"1E";
		elsif bus_a(15 downto 11)="11011" then d_now <= x"E1";
		end if;
	end process;
	d_slow <= transport d_now after access_ns*1 ns;
	d_device <= d_slow when d_slow=d_now and d_now'stable(access_ns*1 ns) and selected='1' and phi2='1' and w_n='1' else
		(others=>'X') when selected='1' and phi2='1' and w_n='1' else
		(others=>'Z') after 10 ns;

	extsel_n <= transport '0' after 80 ns when a_oe='1' and ref_n/='0' and (bus_a(15 downto 12)=x"4" or (bus_a(15 downto 11)="11011" and device_on='1')) else '1' after 30 ns;
	rd5 <= transport cart_on after 100 ns;
	mpd_n <= transport not device_on after 100 ns;

	process(phi2)
	begin
		if falling_edge(phi2) and w_n='0' and reset_n='1' then
			if bus_a(15 downto 8)=x"D5" then
				cart_on <= not bus_a(3);
				if bus_a(3)='0' then cart_bank <= "00"&unsigned(bus_a(1 downto 0)); end if;
			end if;
			if bus_a=x"D1FF" then device_on <= d_bus(0); end if;
			if bus_a=x"D100" then d1_writes <= d1_writes+1; end if;
			if bus_a(15 downto 8)=x"D6" then device_ram(to_integer(unsigned(bus_a(7 downto 0)))) <= d_bus; end if;
		end if;
	end process;


	-- checks at each clock
	process(clk)
		variable position : natural := 0;      -- in the cycle. 0 is the 6502's and ANTIC's first clock
		variable waits : boolean := false;
		variable ticks : integer := 0;
		variable last_marker : std_logic_vector(7 downto 0) := x"00";
		variable t : natural := 0;
		variable sum : unsigned(31 downto 0) := (others=>'0');
		variable shown : natural := 0;
		variable last_vs : std_logic := '0';
	begin
		if rising_edge(clk) and reset_n='1' then
			t := t+1;
			if antic_fetch='1' and not waits and antic_ready='0' then
				assert position=0 report "failure: ANTIC's fetch starts at clock " & integer'image(position) severity failure;
				waits := true;
			end if;
			if antic_ready='1' then
				waits := false;
				if position>slowest then slowest <= position; end if;
				if antic_addr(15 downto 13)="101" and cart_on='1' then
					from_cart <= from_cart+1;
					assert antic_data(7 downto 0)=cart_byte(cart_bank,antic_addr(12 downto 0)) report "failure: ANTIC reads " & to_hstring(antic_data(7 downto 0)) & " at " & to_hstring(antic_addr) severity failure;
				end if;
			end if;
			-- PIA and GTIA's player DMA need this once in each cycle
			if old_enable='1' then ticks := ticks-1; end if;
			if enable_179_early='1' then
				assert not waits report "failure: ANTIC waits longer than a cycle" severity failure;
				position := 0;
				ticks := ticks+1;
				assert ticks>=0 and ticks<=2 report "failure: a tick of the 1.79MHz enable is missing: " & integer'image(ticks) severity failure;
			else position := position+1; end if;
			assert not (d_oe='1' and selected='1' and phi2='1' and w_n='1' and ref_n/='0') report "failure: the core drives the bus as well, at " & to_hstring(a) severity failure;

			if results(16)/=last_marker then
				if results(16)=x"01" then
					report "note: errors of tests 0 to 5: " & to_hstring(results(0)&results(1)&results(2)&results(3)&results(4)&results(5))
						& ", $4000 " & to_hstring(results(8)) & ", $D640 " & to_hstring(results(9)) & ", TRIG3 " & to_hstring(results(10));
				end if;
				case last_marker is
					when x"01" => report "note: 1024 reads of the math pack: " & integer'image(t/32) & " cycles";
					when x"02" => report "note: 1024 reads of RAM: " & integer'image(t/32) & " cycles";
					when x"03" => report "note: 1024 reads of the cartridge: " & integer'image(t/32) & " cycles";
					when others =>
				end case;
				last_marker := results(16);
				t := 0;
			end if;
			sum := (sum(30 downto 0)&sum(31)) + unsigned(std_logic_vector'(vs&hs&blank&r&g&b));
			if vs='1' and last_vs='0' then
				if unsigned(results(16))>=5 and unsigned(results(16))<8 and results(15)/=x"EE" then
					shown := shown+1;
					if shown=2 then report "note: picture " & to_hstring(sum); picture <= sum; end if;
					if shown>2 then assert sum=picture report "failure: the picture changes, " & to_hstring(sum) severity failure; end if;
				end if;
				sum := (others=>'0');
			end if;
			last_vs := vs;
		end if;
	end process;

	process
	begin
		wait until results(15)=x"EE" for 400 ms;
		assert results(15)=x"EE" report "failure: the program doesn't end, at marker " & to_hstring(results(16)) severity failure;
		for i in 0 to 6 loop
			assert results(i)=x"00" report "failure: test " & integer'image(i) & " has " & to_hstring(results(i)) & " errors" severity error;
			if results(i)/=x"00" then failed <= true; end if;
		end loop;
		wait for 1 ns;
		-- something that takes the core's RAM is only possible without regions
		if regions=1 then assert results(8)=x"77" report "failure: $4000 is " & to_hstring(results(8)) severity failure;
		else assert results(8)=x"44" report "failure: $4000 is " & to_hstring(results(8)) severity failure; end if;
		assert vbxe=0 or regions=0 or results(9)=x"10" report "failure: VBXE isn't found" severity failure;
		assert results(10)(0)='1' report "failure: TRIG3" severity failure;
		assert from_cart>1000 report "failure: ANTIC has read little from the cartridge" severity failure;
		assert not failed report "failure: the program's tests" severity failure;
		report "note: passed. ANTIC's slowest byte after clock " & integer'image(slowest) & " of 32, from the cartridge " & integer'image(from_cart);
		finish;
	end process;
end sim;
