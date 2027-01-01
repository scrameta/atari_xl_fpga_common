---------------------------------------------------------------------------
-- Testbench for cpu6502_cache + cpu6502_map_table against real address_decoder.
-- Exercises:
--   * 2-clock read hits across base RAM, PORTB 130XE/320K/576K/1088K banks, Axlon 4MB,
--     internal & SDRAM OS/BASIC/self-test ROMs
--   * PORTB & Axlon bank switching without clearing the cache (verifying hits survive switches)
--   * Writes to ROM must NOT corrupt cached ROM bytes
--   * Uncached regions: $D000-$D7FF chips, VBXE MEMAC windows, PBI regions, emulated cartridges,
--     Atari 800 unfitted RAM, freezer enabled
--   * Firmware writes pulsing CLEAR (while idle and mid-access)
--   * Switching BYPASS (1x <-> turbo) with bypassed writes invalidating lines
--   * ANTIC contention / CPU_FETCH cancellation
---------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.env.all;
use work.address_decoder_pkg.all;

entity tb_cpu6502_cache is
	generic (
		size_bits : integer := 12;
		reg_dec : integer := 0;
		ops : integer := 25000;
		seed : integer := 1
	);
end entity;

architecture sim of tb_cpu6502_cache is
	signal clk : std_logic := '0';
	signal reset_n : std_logic := '0';

	-- CPU stimulus
	signal cpu_fetch : std_logic := '0';
	signal cpu_addr : std_logic_vector(15 downto 0) := (others => '0');
	signal cpu_write_n : std_logic := '1';
	signal cpu_write_data : std_logic_vector(7 downto 0) := (others => '0');
	signal cpu_ready : std_logic;
	signal cpu_read_data : std_logic_vector(7 downto 0);

	-- Map table <-> cache
	signal cached, writable : std_logic;
	signal phys_page : std_logic_vector(11 downto 0);
	signal bypass : std_logic := '0';
	signal clear : std_logic := '0';

	-- Cache <-> address_decoder
	signal dec_cpu_fetch : std_logic;
	signal dec_cpu_ready : std_logic;
	signal dec_data : std_logic_vector(7 downto 0);

	-- Settings
	signal atari800mode : std_logic := '0';
	signal ram_select : std_logic_vector(2 downto 0) := ram_xl_128k;
	signal rom_in_ram : std_logic := '0';
	signal cart_select : std_logic_vector(5 downto 0) := (others => '0');
	signal portb : std_logic_vector(7 downto 0) := x"FF";
	signal freezer_enable : std_logic := '0';
	signal pbi_mpd_n : std_logic := '1';
	signal pbi_regions : std_logic := '1';
	signal pbi_bus_8000, pbi_bus_a000, pbi_bus_d800 : std_logic := '0';
	signal memac_cpu_window : std_logic_vector(15 downto 0) := (others => '0');

	-- Decoder bank/cart outputs
	signal bank_out : std_logic_vector(8 downto 0);
	signal bank_enable_out : std_logic;
	signal self_test_in_bank_out : std_logic;
	signal basic_out : std_logic;
	signal cart_enable_out : std_logic;
	signal cart_rd4_out : std_logic;
	signal cart_rd5_out : std_logic;

	-- Memories behind address_decoder
	signal ram_req, ram_we, ram_done : std_logic := '0';
	signal ram_addr : std_logic_vector(18 downto 0);
	signal ram_data : std_logic_vector(7 downto 0) := (others => '0');

	signal rom_req, rom_we, rom_done : std_logic := '0';
	signal rom_addr : std_logic_vector(21 downto 0);
	signal rom_data : std_logic_vector(7 downto 0) := (others => '0');

	signal sdram_req, sdram_we, sdram_done : std_logic := '0';
	signal sdram_addr : std_logic_vector(22 downto 0);
	signal sdram_data : std_logic_vector(7 downto 0) := (others => '0');

	signal pokey_req, pokey_write_n, pokey_done : std_logic := '0';
	signal pokey_addr : std_logic_vector(7 downto 0);
	signal pokey_data : std_logic_vector(7 downto 0) := (others => '0');

	signal memac_addr : std_logic_vector(15 downto 0);
	signal memac_cpu_acc, memac_antic_acc, memac_check, memac_req, memac_we, memac_done : std_logic := '0';
	signal memac_wdata, memac_rdata : std_logic_vector(7 downto 0) := (others => '0');

	signal pbi_req, pbi_we, pbi_done, pbi_release : std_logic := '0';
	signal pbi_bus_addr, pbi_addr : std_logic_vector(15 downto 0);
	signal pbi_data : std_logic_vector(7 downto 0) := x"A5";
	signal write_data : std_logic_vector(7 downto 0);

	signal gtia_we, antic_we, pia_we, pia_rd, vbxe_we : std_logic;
	signal gtia_data, antic_data, pia_data, vbxe_data : std_logic_vector(7 downto 0) := x"00";

	-- Backdoor firmware memory modification trigger
	signal fw_poke : std_logic := '0';
	signal fw_poke_space : integer := 0; -- 0=ram, 1=sdram, 2=rom
	signal fw_poke_addr : integer := 0;
	signal fw_poke_val : std_logic_vector(7 downto 0) := x"00";

	-- Shared backing arrays for exact golden check (accessible from both memory model & stimulus)
	type byte_array_t is array(natural range <>) of std_logic_vector(7 downto 0);
	shared variable ram_mem : byte_array_t(0 to 131071) := (others => x"00");   -- 128KB internal RAM
	shared variable sdram_mem : byte_array_t(0 to 8388607) := (others => x"00"); -- 8MB SDRAM
	shared variable rom_os_mem : byte_array_t(0 to 16383) := (others => x"00");  -- 16KB internal OS
	shared variable rom_bas_mem : byte_array_t(0 to 8191) := (others => x"00");  -- 8KB internal BASIC
	shared variable memac_mem : byte_array_t(0 to 65535) := (others => x"00");   -- VBXE MEMAC
	shared variable chip_counter : unsigned(7 downto 0) := x"10";
begin
	clk <= not clk after 5 ns;

	memac_check <= memac_cpu_window(to_integer(unsigned(memac_addr(15 downto 12)))) and memac_cpu_acc;

	map_tbl : entity work.cpu6502_map_table
	port map (
		CLK => clk,
		RESET_N => reset_n,
		ATARI800MODE => atari800mode,
		RAM_SELECT => ram_select,
		ROM_IN_RAM => rom_in_ram,
		PORTB => portb,
		BASIC => basic_out,
		BANK => bank_out,
		BANK_CPU => bank_enable_out,
		SELF_TEST_IN_BANK => self_test_in_bank_out,
		PBI_MPD_N => pbi_mpd_n,
		PBI_REGIONS => pbi_regions,
		PBI_BUS_8000 => pbi_bus_8000,
		PBI_BUS_A000 => pbi_bus_a000,
		PBI_BUS_D800 => pbi_bus_d800,
		CART_ENABLE => cart_enable_out,
		CART_RD4 => cart_rd4_out,
		CART_RD5 => cart_rd5_out,
		MEMAC_CPU_WINDOW => memac_cpu_window,
		FREEZER_ENABLE => freezer_enable,
		ADDR => cpu_addr(15 downto 11),
		CACHED => cached,
		WRITABLE => writable,
		PHYS_PAGE => phys_page
	);

	dut : entity work.cpu6502_cache
	generic map (size_bits => size_bits)
	port map (
		CLK => clk,
		RESET_N => reset_n,
		CPU_FETCH => cpu_fetch,
		CPU_ADDR => cpu_addr,
		CPU_WRITE_N => cpu_write_n,
		CPU_WRITE_DATA => cpu_write_data,
		CPU_READY => cpu_ready,
		CPU_READ_DATA => cpu_read_data,
		CACHED => cached,
		WRITABLE => writable,
		PHYS_PAGE => phys_page,
		BYPASS => bypass,
		CLEAR => clear,
		DECODER_FETCH => dec_cpu_fetch,
		DECODER_READY => dec_cpu_ready,
		DECODER_DATA => dec_data
	);

	decoder : entity work.address_decoder
	generic map (system => system_atari, low_memory => 0, internal_ram => 131072, ram_address_width => 19, registered_decoder => reg_dec)
	port map (
		CLK => clk,
		RESET_N => reset_n,
		ANTIC_FETCH => '0',
		ANTIC_ADDR => x"0000",
		MEMORY_READY_ANTIC => open,
		CPU_FETCH => dec_cpu_fetch,
		CPU_ADDR => cpu_addr,
		CPU_WRITE_N => cpu_write_n,
		CPU_WRITE_DATA => cpu_write_data,
		MEMORY_READY_CPU => dec_cpu_ready,
		DMA_FETCH => '0',
		DMA_ADDR => x"0000",
		DMA_WRITE_ENABLE => '0',
		DMA_WRITE_DATA => x"00",
		MEMORY_READY_DMA => open,
		MEMORY_DATA => dec_data,
		MEMORY_CACHE_DATA => open,
		ATARI800MODE => atari800mode,
		RAM_SELECT => ram_select,
		ROM_IN_RAM => rom_in_ram,
		CART_SELECT => cart_select,
		COVOX_SWITCH => '0',
		VBXE_SWITCH => '1',
		VBXE_REG_BASE => '0',
		PORTB => portb,
		FREEZER_ENABLE => freezer_enable,
		FREEZER_ACTIVATE => '0',
		FREEZER_STATE_OUT => open,
		HALT => '0',
		VBXE_HIDE => open,
		PBI_ADDR => pbi_addr,
		WRITE_DATA => write_data,
		RAM_REQUEST => ram_req,
		RAM_ADDR => ram_addr,
		RAM_WR_ENABLE => ram_we,
		RAM_DATA => ram_data,
		RAM_REQUEST_COMPLETE => ram_done,
		ROM_REQUEST => rom_req,
		ROM_ADDR => rom_addr,
		ROM_WR_ENABLE => rom_we,
		ROM_DATA => rom_data,
		ROM_REQUEST_COMPLETE => rom_done,
		SDRAM_REQUEST => sdram_req,
		SDRAM_ADDR => sdram_addr,
		SDRAM_WRITE_EN => sdram_we,
		SDRAM_DATA => sdram_data,
		SDRAM_REQUEST_COMPLETE => sdram_done,
		GTIA_WR_ENABLE => gtia_we,
		GTIA_DATA => gtia_data,
		CACHE_GTIA_DATA => x"00",
		ANTIC_WR_ENABLE => antic_we,
		ANTIC_DATA => antic_data,
		CACHE_ANTIC_DATA => x"00",
		PIA_WR_ENABLE => pia_we,
		PIA_RD_ENABLE => pia_rd,
		PIA_DATA => pia_data,
		POKEY_REQUEST => pokey_req,
		POKEY_ADDR => pokey_addr,
		POKEY_WRITE_N => pokey_write_n,
		POKEY_DATA => pokey_data,
		CACHE_POKEY_DATA => x"00",
		POKEY_REQUEST_COMPLETE => pokey_done,
		VBXE_WRITE_ENABLE => vbxe_we,
		VBXE_SOFT_RESET => open,
		VBXE_DATA => vbxe_data,
		CACHE_VBXE_DATA => x"00",
		MEMAC_ADDRESS => memac_addr,
		MEMAC_CPU_ACCESS => memac_cpu_acc,
		MEMAC_ANTIC_ACCESS => memac_antic_acc,
		MEMAC_CHECK => memac_check,
		MEMAC_REQUEST => memac_req,
		MEMAC_WRITE_ENABLE => memac_we,
		MEMAC_DATA_WRITE => memac_wdata,
		MEMAC_DATA_READ => memac_rdata,
		MEMAC_REQUEST_COMPLETE => memac_done,
		PBI_REQUEST => pbi_req,
		PBI_BUS_ADDR => pbi_bus_addr,
		PBI_WR_ENABLE => pbi_we,
		PBI_DATA => pbi_data,
		PBI_REQUEST_COMPLETE => pbi_done,
		PBI_RELEASE => pbi_release,
		PBI_MPD_N => pbi_mpd_n,
		PBI_TAKEOVER => '0',
		PBI_REGIONS => pbi_regions,
		PBI_WINDOW => '1',
		PBI_BUS_8000 => pbi_bus_8000,
		PBI_BUS_A000 => pbi_bus_a000,
		PBI_BUS_D800 => pbi_bus_d800,
		PBI_CPU_WAIT => open,
		CART_RD5 => '0',
		CART_TRIG3_OUT => open,
		CPU_BANK_OUT => bank_out,
		CPU_BANK_ENABLE_OUT => bank_enable_out,
		CPU_SELF_TEST_IN_BANK_OUT => self_test_in_bank_out,
		CPU_BASIC_OUT => basic_out,
		CPU_CART_ENABLE_OUT => cart_enable_out,
		CPU_CART_RD4_OUT => cart_rd4_out,
		CPU_CART_RD5_OUT => cart_rd5_out,
		STATE_REG_OUT => open
	);

	-- Simple behavioral memory and chip models
	process(clk)
		variable sdram_cnt : integer := 0;
		variable sdram_a : integer := 0;
		variable sdram_w : std_logic := '0';
		variable pokey_cnt : integer := 0;
		variable memac_cnt : integer := 0;
		variable pbi_cnt : integer := 0;
	begin
		if rising_edge(clk) then
			if reset_n = '0' then
				ram_done <= '0';
				rom_done <= '0';
				sdram_done <= '0';
				pokey_done <= '0';
				memac_done <= '0';
				pbi_done <= '0';
				sdram_cnt := 0;
				pokey_cnt := 0;
				memac_cnt := 0;
				pbi_cnt := 0;
			else
				-- Backdoor firmware write
				if fw_poke = '1' then
					if fw_poke_space = 0 then
						ram_mem(fw_poke_addr) := fw_poke_val;
					elsif fw_poke_space = 1 then
						sdram_mem(fw_poke_addr) := fw_poke_val;
					else
						rom_os_mem(fw_poke_addr) := fw_poke_val;
					end if;
				end if;

				-- Internal RAM (1-clock read/write latency like internalromram)
				ram_done <= ram_req;
				if ram_req = '1' then
					ram_data <= ram_mem(to_integer(unsigned(ram_addr(16 downto 0))));
					if ram_we = '1' then
						ram_mem(to_integer(unsigned(ram_addr(16 downto 0)))) := write_data;
					end if;
				end if;

				-- Internal ROM (1-clock read latency)
				rom_done <= rom_req;
				if rom_req = '1' then
					if rom_addr(15) = '1' then
						rom_data <= rom_bas_mem(to_integer(unsigned(rom_addr(12 downto 0))));
					else
						rom_data <= rom_os_mem(to_integer(unsigned(rom_addr(13 downto 0))));
					end if;
				end if;

				-- SDRAM (3-clock latency)
				sdram_done <= '0';
				if sdram_req = '1' then
					sdram_cnt := 3;
					sdram_a := to_integer(unsigned(sdram_addr));
					sdram_w := sdram_we;
				elsif sdram_cnt > 0 then
					sdram_cnt := sdram_cnt - 1;
					if sdram_cnt = 0 then
						sdram_done <= '1';
						sdram_data <= sdram_mem(sdram_a);
						if sdram_w = '1' then
							sdram_mem(sdram_a) := write_data;
						end if;
					end if;
				end if;

				-- Pokey (2-clock latency, dynamic data so caching would be caught!)
				pokey_done <= '0';
				if pokey_req = '1' then
					pokey_cnt := 2;
				elsif pokey_cnt > 0 then
					pokey_cnt := pokey_cnt - 1;
					if pokey_cnt = 0 then
						pokey_done <= '1';
						chip_counter := chip_counter + 1;
						pokey_data <= std_logic_vector(chip_counter);
					end if;
				end if;

				-- Chips return varying data each clock so caching them is caught immediately
				gtia_data <= std_logic_vector(chip_counter xor x"11");
				antic_data <= std_logic_vector(chip_counter xor x"22");
				pia_data <= std_logic_vector(chip_counter xor x"33");
				vbxe_data <= std_logic_vector(chip_counter xor x"44");

				-- VBXE MEMAC (2-clock latency)
				memac_done <= '0';
				if memac_req = '1' then
					memac_cnt := 2;
				elsif memac_cnt > 0 then
					memac_cnt := memac_cnt - 1;
					if memac_cnt = 0 then
						memac_done <= '1';
						memac_rdata <= memac_mem(to_integer(unsigned(memac_addr)));
						if memac_we = '1' then
							memac_mem(to_integer(unsigned(memac_addr))) := memac_wdata;
						end if;
					end if;
				end if;

				-- PBI (2-clock latency)
				pbi_done <= '0';
				if pbi_req = '1' then
					pbi_cnt := 2;
				elsif pbi_cnt > 0 then
					pbi_cnt := pbi_cnt - 1;
					if pbi_cnt = 0 then
						pbi_done <= '1';
						pbi_data <= pbi_bus_addr(7 downto 0) xor x"C3";
					end if;
				end if;
			end if;
		end if;
	end process;

	-- Main test stimulus & verification
	process
		variable s1, s2 : positive := seed;
		variable hits, misses, writes, uncached_reads : integer := 0;
		variable clocks : integer;
		variable got, expected : std_logic_vector(7 downto 0);
		variable addr_v : std_logic_vector(15 downto 0);
		variable wdata_v : std_logic_vector(7 downto 0);
		variable was_hit : boolean;
		constant layout : sdram_layout_t := sdram_layout(0);

		impure function rnd(n : integer) return integer is
			variable x : real;
		begin
			uniform(s1, s2, x);
			return integer(floor(x * real(n)));
		end;

		procedure do_read(a : std_logic_vector(15 downto 0); res : out std_logic_vector(7 downto 0); cyc : out integer; hit_out : out boolean) is
			variable c : integer := 0;
			variable touched_dec : boolean := false;
		begin
			cpu_addr <= a;
			cpu_write_n <= '1';
			cpu_fetch <= '1';
			loop
				wait until rising_edge(clk);
				c := c + 1;
				if dec_cpu_fetch = '1' or dec_cpu_ready = '1' then
					touched_dec := true;
				end if;
				if cpu_ready = '1' then
					res := cpu_read_data;
					exit;
				end if;
				assert c < 30 report "timeout on read " & to_hstring(a) severity failure;
			end loop;
			cpu_fetch <= '0';
			cyc := c;
			hit_out := not touched_dec;
		end;

		procedure do_write(a : std_logic_vector(15 downto 0); d : std_logic_vector(7 downto 0); cyc : out integer) is
			variable c : integer := 0;
		begin
			cpu_addr <= a;
			cpu_write_n <= '0';
			cpu_write_data <= d;
			cpu_fetch <= '1';
			loop
				wait until rising_edge(clk);
				c := c + 1;
				if cpu_ready = '1' then
					exit;
				end if;
				assert c < 30 report "timeout on write " & to_hstring(a) severity failure;
			end loop;
			cpu_fetch <= '0';
			cyc := c;
		end;

		-- Query the exact golden byte directly by bypassing the cache
		procedure golden_read(a : std_logic_vector(15 downto 0); res : out std_logic_vector(7 downto 0)) is
			variable saved_bypass : std_logic;
			variable dummy : integer;
			variable dummy_hit : boolean;
		begin
			saved_bypass := bypass;
			bypass <= '1';
			do_read(a, res, dummy, dummy_hit);
			bypass <= saved_bypass;
		end;
	begin
		-- Initialize backing memories with distinct deterministic patterns
		for i in 0 to 131071 loop
			ram_mem(i) := std_logic_vector(to_unsigned((i * 37 + 13) mod 256, 8));
		end loop;
		for i in 0 to 16383 loop
			rom_os_mem(i) := std_logic_vector(to_unsigned((i * 17 + 16#A0#) mod 256, 8));
			sdram_mem(to_integer(unsigned(layout.os)) + i) := std_logic_vector(to_unsigned((i * 19 + 16#50#) mod 256, 8));
		end loop;
		for i in 0 to 8191 loop
			rom_bas_mem(i) := std_logic_vector(to_unsigned((i * 23 + 16#30#) mod 256, 8));
			sdram_mem(to_integer(unsigned(layout.basic)) + i) := std_logic_vector(to_unsigned((i * 29 + 16#70#) mod 256, 8));
		end loop;
		-- Extended RAM banks in SDRAM (128KB..1088KB + Axlon sample regions)
		for i in 131072 to 1114111 loop
			sdram_mem(i) := std_logic_vector(to_unsigned((i * 41 + 7) mod 256, 8));
		end loop;
		for i in 0 to 65535 loop
			memac_mem(i) := std_logic_vector(to_unsigned((i * 11 + 16#E1#) mod 256, 8));
		end loop;

		reset_n <= '0';
		wait for 50 ns;
		reset_n <= '1';
		-- Wait for initial clear sweep (2**(size_bits-4) lines)
		for i in 1 to 2**(size_bits - 4) + 10 loop
			wait until rising_edge(clk);
		end loop;

		-----------------------------------------------------------------------
		-- 1. Directed test: 2-clock hit, PORTB bank switch WITHOUT clear!
		-----------------------------------------------------------------------
		ram_select <= ram_xl_320k_rambo; -- banks 16..31 are in SDRAM (>128KB)
		portb <= x"FF"; -- base RAM at $4000, OS on, BASIC off, self-test off
		wait until rising_edge(clk);
		wait until rising_edge(clk);

		-- Write distinct values into base RAM $4123 and 4 different extended banks at $4123
		do_write(x"4123", x"11", clocks);
		portb <= x"E3"; -- bank 0 of 320K (PORTB(4)=0, bits 6,5,3,2 = 1100)
		wait until rising_edge(clk);
		do_write(x"4123", x"22", clocks);
		portb <= x"E7"; -- bank 1
		wait until rising_edge(clk);
		do_write(x"4123", x"33", clocks);
		portb <= x"EB"; -- bank 2
		wait until rising_edge(clk);
		do_write(x"4123", x"44", clocks);

		-- Read each bank back once (miss -> fill), then read again (MUST hit in 2 clocks!)
		portb <= x"FF"; wait until rising_edge(clk);
		do_read(x"4123", got, clocks, was_hit); assert got = x"11" report "base RAM read mismatch" severity failure;
		do_read(x"4123", got, clocks, was_hit);
		assert got = x"11" and clocks = 2 and was_hit
			report "expected 2-clock hit on base RAM, got clocks=" & integer'image(clocks) severity failure;

		-- Switch to bank 0 (in SDRAM!), miss once, then hit in 2 clocks!
		portb <= x"E3"; wait until rising_edge(clk);
		do_read(x"4123", got, clocks, was_hit); assert got = x"22" report "bank 0 read mismatch" severity failure;
		do_read(x"4123", got, clocks, was_hit);
		assert got = x"22" and clocks = 2 and was_hit
			report "expected 2-clock hit on SDRAM bank 0" severity failure;

		-- Switch BACK to base RAM without clearing: test different line offsets ($4123 in base vs $4234 in bank 0)
		portb <= x"FF"; wait until rising_edge(clk);
		do_write(x"4123", x"A1", clocks);
		do_read(x"4123", got, clocks, was_hit); assert got = x"A1" severity failure;
		portb <= x"E3"; wait until rising_edge(clk);
		do_write(x"4234", x"B2", clocks);
		do_read(x"4234", got, clocks, was_hit); assert got = x"B2" severity failure;
		-- Now switch back to base RAM: $4123 MUST STILL BE A 2-CLOCK HIT!
		portb <= x"FF"; wait until rising_edge(clk);
		do_read(x"4123", got, clocks, was_hit);
		assert got = x"A1" and clocks = 2 and was_hit
			report "bank switch lost cached line at different index!" severity failure;

		-----------------------------------------------------------------------
		-- 2. Directed test: Write to ROM must NOT corrupt cached ROM bytes
		-----------------------------------------------------------------------
		portb <= x"FD"; -- OS on ($C000-$FFFF), BASIC on ($A000-$BFFF), Self-test off
		rom_in_ram <= '0';
		wait until rising_edge(clk);
		wait until rising_edge(clk);
		do_read(x"E005", got, clocks, was_hit);
		expected := rom_os_mem(16#2005#);
		assert got = expected report "OS ROM initial read mismatch" severity failure;
		-- Write bogus byte to $E005 (ROM)
		do_write(x"E005", x"5A", clocks);
		-- Read back: MUST still return OS ROM byte in 2 clocks!
		do_read(x"E005", got, clocks, was_hit);
		assert got = expected and clocks = 2 and was_hit
			report "write to ROM corrupted cached ROM byte!" severity failure;

		-- Switch ROM_IN_RAM from 0 to 1 without clear: MUST return SDRAM OS byte, NOT internal OS!
		rom_in_ram <= '1';
		wait until rising_edge(clk);
		do_read(x"E005", got, clocks, was_hit);
		assert got = sdram_mem(to_integer(unsigned(layout.os)) + 16#2005#)
			report "ROM_IN_RAM switch returned stale internal OS byte!" severity failure;
		rom_in_ram <= '0';
		wait until rising_edge(clk);

		-----------------------------------------------------------------------
		-- 3. Directed test: Self-test 2KB ($5000-$57FF) vs RAM ($5800-$5FFF)
		-----------------------------------------------------------------------
		portb <= x"7F"; -- Self-test ON ($5000-$57FF), OS on, BASIC off
		wait until rising_edge(clk);
		wait until rising_edge(clk);
		do_read(x"5010", got, clocks, was_hit);
		assert got = rom_os_mem(16#1010#) report "Self-test read mismatch" severity failure;
		do_read(x"5810", got, clocks, was_hit);
		assert got = ram_mem(16#5810#) report "RAM at $5810 mismatch while self-test on" severity failure;
		-- Write to $5010 (self-test ROM) must NOT alter cached self-test byte
		do_write(x"5010", x"99", clocks);
		do_read(x"5010", got, clocks, was_hit);
		assert got = rom_os_mem(16#1010#) report "Write to self-test corrupted cache!" severity failure;

		-----------------------------------------------------------------------
		-- 4. Directed test: VBXE MEMAC window uncached
		-----------------------------------------------------------------------
		portb <= x"FF";
		memac_cpu_window <= x"0010"; -- $4000-$4FFF mapped to VBXE MEMAC
		wait until rising_edge(clk);
		wait until rising_edge(clk);
		do_read(x"4123", got, clocks, was_hit);
		assert got = memac_mem(16#4123#) and not was_hit
			report "MEMAC read hit cache or wrong data!" severity failure;
		-- Modify MEMAC behind cache (like VBXE blitter) and read again: MUST NOT be cached!
		memac_mem(16#4123#) := x"FE";
		do_read(x"4123", got, clocks, was_hit);
		assert got = x"FE" and not was_hit
			report "MEMAC was cached!" severity failure;
		memac_cpu_window <= x"0000";
		wait until rising_edge(clk);

		-----------------------------------------------------------------------
		-- 5. Directed test: Firmware write + CLEAR pulse invalidates cache
		-----------------------------------------------------------------------
		do_read(x"0200", got, clocks, was_hit);
		do_read(x"0200", got, clocks, was_hit);
		assert clocks = 2 and was_hit report "expected hit at $0200" severity failure;

		-- Firmware pokes $0200 and pulses CLEAR
		fw_poke <= '1'; fw_poke_space <= 0; fw_poke_addr <= 16#0200#; fw_poke_val <= x"77";
		clear <= '1';
		wait until rising_edge(clk);
		fw_poke <= '0'; clear <= '0';
		-- Immediate read while clear is still sweeping MUST see x"77" (passes through uncached!)
		do_read(x"0200", got, clocks, was_hit);
		assert got = x"77" report "CLEAR did not invalidate $0200 immediately!" severity failure;
		for i in 1 to 2**(size_bits - 4) + 10 loop wait until rising_edge(clk); end loop;

		-----------------------------------------------------------------------
		-- 6. Directed test: BYPASS (1x) write invalidates cached line
		-----------------------------------------------------------------------
		do_read(x"0300", got, clocks, was_hit);
		do_read(x"0300", got, clocks, was_hit);
		assert clocks = 2 and was_hit report "expected hit at $0300" severity failure;

		bypass <= '1';
		do_write(x"0300", x"CC", clocks);
		bypass <= '0';
		do_read(x"0300", got, clocks, was_hit);
		assert got = x"CC" report "Bypassed write left stale data in cache!" severity failure;

		-----------------------------------------------------------------------
		-- 7. Directed test: ANTIC cancellation (CPU_FETCH drops after 1 clock)
		-----------------------------------------------------------------------
		cpu_addr <= x"0300";
		cpu_write_n <= '1';
		cpu_fetch <= '1';
		wait until rising_edge(clk);
		cpu_fetch <= '0'; -- cancelled before hit completes
		wait until rising_edge(clk);
		-- Next real read MUST still succeed cleanly
		do_read(x"0300", got, clocks, was_hit);
		assert got = x"CC" and clocks = 2 and was_hit report "CPU_FETCH cancellation broke cache FSM!" severity failure;

		-----------------------------------------------------------------------
		-- 8. Randomized stress test (25,000 ops across all modes & settings)
		-----------------------------------------------------------------------
		for op in 1 to ops loop
			-- Occasionally change settings/banks/bypass/firmware poke
			if op mod 40 = 0 then
				case rnd(6) is
					when 0 => ram_select <= ram_xl_64k;
					when 1 => ram_select <= ram_xl_128k;
					when 2 => ram_select <= ram_xl_320k_compy;
					when 3 => ram_select <= ram_xl_576k_rambo;
					when 4 => ram_select <= ram_xl_1088k_rambo;
					when others => ram_select <= ram_xl_4mb_axlon;
				end case;
				atari800mode <= '0';
				if rnd(5) = 0 then
					atari800mode <= '1';
					case rnd(5) is
						when 0 => ram_select <= ram_800_8k;
						when 1 => ram_select <= ram_800_16k;
						when 2 => ram_select <= ram_800_32k;
						when 3 => ram_select <= ram_800_48k;
						when others => ram_select <= ram_800_52k;
					end case;
				end if;
				rom_in_ram <= '0'; if rnd(2) = 1 then rom_in_ram <= '1'; end if;
				pbi_bus_8000 <= '0'; if rnd(6) = 0 then pbi_bus_8000 <= '1'; end if;
				pbi_bus_a000 <= '0'; if rnd(6) = 0 then pbi_bus_a000 <= '1'; end if;
				pbi_bus_d800 <= '0'; if rnd(6) = 0 then pbi_bus_d800 <= '1'; end if;
				pbi_mpd_n <= '1'; if rnd(6) = 0 then pbi_mpd_n <= '0'; end if;
				freezer_enable <= '0'; if rnd(8) = 0 then freezer_enable <= '1'; end if;
				memac_cpu_window <= (others => '0');
				if rnd(4) = 0 then
					memac_cpu_window(rnd(16)) <= '1';
				end if;
				wait until rising_edge(clk);
			end if;

			if op mod 15 = 0 then
				portb <= std_logic_vector(to_unsigned(rnd(256), 8));
				wait until rising_edge(clk);
			end if;

			if op mod 25 = 0 then
				bypass <= '0'; if rnd(4) = 0 then bypass <= '1'; end if;
			end if;

			if op mod 1000 = 0 then
				-- Firmware write + clear pulse
				fw_poke <= '1';
				fw_poke_space <= 0;
				fw_poke_addr <= rnd(131072);
				fw_poke_val <= std_logic_vector(to_unsigned(rnd(256), 8));
				clear <= '1';
				wait until rising_edge(clk);
				fw_poke <= '0';
				clear <= '0';
			end if;

			-- Pick address with locality across distinct and colliding cache lines
			case rnd(8) is
				when 0 => addr_v := x"00" & std_logic_vector(to_unsigned(rnd(32), 8)); -- zero page (lines 0..1)
				when 1 => addr_v := x"01" & std_logic_vector(to_unsigned(rnd(32), 8)); -- stack (lines 16..17)
				when 2 => addr_v := x"42" & std_logic_vector(to_unsigned(rnd(32), 8)); -- banked $4200 (lines 32..33)
				when 3 => addr_v := x"50" & std_logic_vector(to_unsigned(rnd(32), 8)); -- self-test $5000 (collides with 0..1)
				when 4 => addr_v := x"A4" & std_logic_vector(to_unsigned(rnd(32), 8)); -- BASIC / cart (lines 64..65)
				when 5 => addr_v := x"D0" & std_logic_vector(to_unsigned(rnd(32), 8)); -- chips $D0xx (never cached)
				when 6 => addr_v := x"E6" & std_logic_vector(to_unsigned(rnd(32), 8)); -- OS ROM (lines 96..97)
				when others => addr_v := std_logic_vector(to_unsigned(rnd(65536), 16));
			end case;

			if rnd(4) = 0 then
				-- Write
				wdata_v := std_logic_vector(to_unsigned(rnd(256), 8));
				do_write(addr_v, wdata_v, clocks);
				writes := writes + 1;
			else
				-- Read and compare against uncached golden read (skip dynamic chips $D000-$D7FF)
				do_read(addr_v, got, clocks, was_hit);
				if was_hit then
					hits := hits + 1;
					assert clocks = 2 report "cache hit took " & integer'image(clocks) & " clocks!" severity failure;
				else
					misses := misses + 1;
				end if;
				if addr_v(15 downto 11) /= "11010" then
					golden_read(addr_v, expected);
					assert got = expected
						report "MISMATCH at op=" & integer'image(op)
							& " addr=" & to_hstring(addr_v)
							& " got=" & to_hstring(got)
							& " exp=" & to_hstring(expected)
							& " portb=" & to_hstring(portb)
							& " 800=" & std_logic'image(atari800mode)
							& " ram=" & to_string(ram_select)
							& " rom_in_ram=" & std_logic'image(rom_in_ram)
						severity failure;
				else
					-- Chips MUST NEVER hit the cache
					assert not was_hit
						report "CHIP ADDRESS HIT CACHE at " & to_hstring(addr_v) severity failure;
					uncached_reads := uncached_reads + 1;
				end if;
			end if;
		end loop;

		assert hits > 500 report "expected >500 cache hits in random test, got " & integer'image(hits) severity failure;
		report "PASSED: ops=" & integer'image(ops)
			& " hits=" & integer'image(hits)
			& " misses=" & integer'image(misses)
			& " writes=" & integer'image(writes)
			& " chip_reads=" & integer'image(uncached_reads);
		finish;
	end process;
end architecture;
