---------------------------------------------------------------------------
-- (c) 2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- Registered 2KB-slot memory map table for the 6502 cache.
--
-- The Atari's 64K is divided into 32 slots of 2KB (ADDR 15 downto 11) so that 2KB regions
-- ($5000-$57FF self-test ROM and $D000-$D7FF chips) are represented exactly alongside 4KB VBXE
-- MEMAC windows, 8KB cartridges/BASIC, and 16KB PORTB/Axlon banks.
--
-- The map is decoded into registers whenever PORTB, banks, MEMAC, or settings change, so the
-- cache's fast tag-compare path only indexes these registers and never goes through the MMU
-- equations. Because each slot yields a unique 12-bit physical 2KB page number (RAM, extended
-- banks, internal/SDRAM OS and BASIC), switching PORTB or Axlon banks requires no cache clear.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;
USE work.address_decoder_pkg.all;

ENTITY cpu6502_map_table IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- settings and bank state
	ATARI800MODE : IN STD_LOGIC;
	RAM_SELECT : IN STD_LOGIC_VECTOR(2 downto 0);
	ROM_IN_RAM : IN STD_LOGIC;
	PORTB : IN STD_LOGIC_VECTOR(7 downto 0);
	BASIC : IN STD_LOGIC;
	BANK : IN STD_LOGIC_VECTOR(8 downto 0);
	BANK_CPU : IN STD_LOGIC;
	SELF_TEST_IN_BANK : IN STD_LOGIC;

	PBI_MPD_N : IN STD_LOGIC;
	PBI_REGIONS : IN STD_LOGIC;
	PBI_BUS_8000 : IN STD_LOGIC;
	PBI_BUS_A000 : IN STD_LOGIC;
	PBI_BUS_D800 : IN STD_LOGIC;

	CART_ENABLE : IN STD_LOGIC;
	CART_RD4 : IN STD_LOGIC;
	CART_RD5 : IN STD_LOGIC;

	MEMAC_CPU_WINDOW : IN STD_LOGIC_VECTOR(15 downto 0);
	FREEZER_ENABLE : IN STD_LOGIC;

	-- fast lookup for CPU_ADDR(15 downto 11)
	ADDR : IN STD_LOGIC_VECTOR(15 downto 11);
	CACHED : OUT STD_LOGIC;
	WRITABLE : OUT STD_LOGIC;
	BANK_RAM_OUT : OUT STD_LOGIC;
	PHYS_PAGE : OUT STD_LOGIC_VECTOR(11 downto 0)
);
END cpu6502_map_table;

ARCHITECTURE vhdl OF cpu6502_map_table IS
	constant kind_base_ram : std_logic_vector(1 downto 0) := "00";
	constant kind_bank_ram : std_logic_vector(1 downto 0) := "01";
	constant kind_os_rom   : std_logic_vector(1 downto 0) := "10";
	constant kind_basic    : std_logic_vector(1 downto 0) := "11";

	type kind_array_t is array(0 to 31) of std_logic_vector(1 downto 0);

	signal cached_reg, cached_next : std_logic_vector(31 downto 0);
	signal writable_reg, writable_next : std_logic_vector(31 downto 0);
	signal kind_reg, kind_next : kind_array_t;
	signal bank_reg, bank_next : std_logic_vector(8 downto 0);
	signal rom_in_ram_reg, rom_in_ram_next : std_logic;
BEGIN
	process(CLK, RESET_N)
	begin
		if (RESET_N = '0') then
			cached_reg <= (others => '0');
			writable_reg <= (others => '0');
			kind_reg <= (others => kind_base_ram);
			bank_reg <= (others => '0');
			rom_in_ram_reg <= '0';
		elsif (CLK'event and CLK = '1') then
			cached_reg <= cached_next;
			writable_reg <= writable_next;
			kind_reg <= kind_next;
			bank_reg <= bank_next;
			rom_in_ram_reg <= rom_in_ram_next;
		end if;
	end process;

	bank_next <= BANK;
	rom_in_ram_next <= ROM_IN_RAM;

	-- Compute all 32 2KB slots in parallel from current settings/banks (registered each clock).
	process(ATARI800MODE, RAM_SELECT, PORTB, BASIC, BANK_CPU, SELF_TEST_IN_BANK,
		PBI_MPD_N, PBI_REGIONS, PBI_BUS_8000, PBI_BUS_A000, PBI_BUS_D800,
		CART_ENABLE, CART_RD4, CART_RD5, MEMAC_CPU_WINDOW, FREEZER_ENABLE)
		variable mmu_rd4, mmu_rd5, mmu_mpd_n, mmu_ren, mmu_be_n, mmu_map_n : std_logic;
		variable a : std_logic_vector(4 downto 0);
		variable s4, s5, io, os, basic_en, c000_is_ram, os_rom, cart_area, ram_area : std_logic;
		variable ram_fitted, pbi_bus, memac_hit : std_logic;
	begin
		mmu_rd4 := CART_ENABLE and CART_RD4;
		mmu_rd5 := CART_ENABLE and CART_RD5;
		mmu_mpd_n := PBI_MPD_N or ATARI800MODE;
		mmu_ren := PORTB(0) or ATARI800MODE;
		mmu_be_n := not(BASIC) or ATARI800MODE;
		mmu_map_n := PORTB(7) or ATARI800MODE or (BANK_CPU and not(SELF_TEST_IN_BANK));

		for i in 0 to 31 loop
			a := std_logic_vector(to_unsigned(i, 5));

			-- Match mmu.vhdl equations for ADDR(15 downto 11) = a
			s4 := '0';
			s5 := '0';
			io := '0';
			os := '0';
			basic_en := '0';

			if (a(4 downto 2) = "100") then
				s4 := mmu_rd4;
			end if;
			if (a(4 downto 2) = "101") then
				s5 := mmu_rd5;
				basic_en := not(mmu_be_n) and not(mmu_rd5);
			end if;
			if (a = "11010") then
				io := '1';
			end if;
			if (a(4 downto 2) = "111" or a(4 downto 1) = "1100"
				or (a = "11011" and mmu_mpd_n = '1')
				or (a = "01010" and mmu_map_n = '0')) then
				os := mmu_ren;
			end if;

			c000_is_ram := '0';
			if (ATARI800MODE = '1' and a(4 downto 1) = "1100") then
				c000_is_ram := '1';
			end if;

			os_rom := os and not(c000_is_ram);
			cart_area := s4 or s5;
			ram_area := not(s4 or s5 or basic_en or os or io) or c000_is_ram;

			-- Match atari_map.vhdl ram_fitted
			ram_fitted := '1';
			if (ATARI800MODE = '1') then
				case RAM_SELECT is
					when ram_800_8k =>
						if (i >= 4) then ram_fitted := '0'; end if;
					when ram_800_16k =>
						if (i >= 8) then ram_fitted := '0'; end if;
					when ram_800_32k =>
						if (i >= 16) then ram_fitted := '0'; end if;
					when ram_800_48k | ram_800_4mb_axlon =>
						if (i >= 24) then ram_fitted := '0'; end if;
					when others =>
				end case;
			end if;

			-- Match pbi_area.vhdl external bus regions
			pbi_bus := '0';
			if (PBI_REGIONS = '1') then
				if (a(4 downto 2) = "100") then
					pbi_bus := PBI_BUS_8000;
				elsif (a(4 downto 2) = "101") then
					pbi_bus := PBI_BUS_A000;
				elsif (a = "11011") then
					pbi_bus := PBI_BUS_D800 and not(ATARI800MODE);
				end if;
			end if;

			memac_hit := MEMAC_CPU_WINDOW(i / 2);

			cached_next(i) <= '0';
			writable_next(i) <= '0';
			kind_next(i) <= kind_base_ram;

			if (FREEZER_ENABLE = '0' and pbi_bus = '0' and io = '0' and cart_area = '0') then
				if (basic_en = '1') then
					cached_next(i) <= '1';
					kind_next(i) <= kind_basic;
				elsif (os_rom = '1') then
					cached_next(i) <= '1';
					kind_next(i) <= kind_os_rom;
				elsif (ram_area = '1' and ram_fitted = '1' and memac_hit = '0') then
					cached_next(i) <= '1';
					writable_next(i) <= '1';
					if (BANK_CPU = '1' and a(4 downto 3) = "01") then
						kind_next(i) <= kind_bank_ram;
					else
						kind_next(i) <= kind_base_ram;
					end if;
				end if;
			end if;
		end loop;
	end process;

	-- Fast lookup from registered table
	process(ADDR, cached_reg, writable_reg, kind_reg, bank_reg, rom_in_ram_reg)
		variable slot : integer range 0 to 31;
		variable k : std_logic_vector(1 downto 0);
	begin
		slot := to_integer(unsigned(ADDR));
		k := kind_reg(slot);
		CACHED <= cached_reg(slot);
		WRITABLE <= writable_reg(slot);
		if (k = kind_bank_ram) then
			BANK_RAM_OUT <= '1';
		else
			BANK_RAM_OUT <= '0';
		end if;
		case k is
			when kind_base_ram =>
				PHYS_PAGE <= "0000000" & ADDR;
			when kind_bank_ram =>
				PHYS_PAGE <= bank_reg & ADDR(13 downto 11);
			when kind_os_rom =>
				PHYS_PAGE <= "1111000" & rom_in_ram_reg & '0' & ADDR(13 downto 11);
			when others => -- kind_basic
				PHYS_PAGE <= "1111000" & rom_in_ram_reg & "10" & ADDR(12 downto 11);
		end case;
	end process;
END vhdl;
