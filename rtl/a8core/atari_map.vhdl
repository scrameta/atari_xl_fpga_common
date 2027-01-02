---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- The XL/XE and 800 memory map: where does an access go? Only logic, so each master can have its own. All is decoded from
-- the address at once, before it is known which master has the memory.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE ieee.numeric_std.all;
USE work.address_decoder_pkg.all;

ENTITY atari_map IS
GENERIC
(
	low_memory : integer := 0;
	internal_ram : integer := 0
);
PORT
(
	ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	WRITE_ENABLE : IN STD_LOGIC;

	-- settings
	ATARI800MODE : IN STD_LOGIC;
	RAM_SELECT : IN STD_LOGIC_VECTOR(2 downto 0);
	ROM_IN_RAM : IN STD_LOGIC;
	VBXE_SWITCH : IN STD_LOGIC;
	VBXE_REG_BASE : IN STD_LOGIC;
	COVOX_SWITCH : IN STD_LOGIC;

	-- what the program has switched
	PORTB : IN STD_LOGIC_VECTOR(7 downto 0);
	BASIC : IN STD_LOGIC; -- as portb(1), see ram_banks
	MPD_N : IN STD_LOGIC;
	CART_ENABLE : IN STD_LOGIC;
	CART_RD4 : IN STD_LOGIC;
	CART_RD5 : IN STD_LOGIC;
	CART_WRITABLE : IN STD_LOGIC := '0'; -- 1: allow writes to cartridge RAM (e.g. Veronica window)
	FREEZER_TAKE : IN STD_LOGIC;
	BANK : IN STD_LOGIC_VECTOR(8 downto 0); -- at $4000-$7FFF
	BANK_ENABLE : IN STD_LOGIC; -- for this master
	SELF_TEST_IN_BANK : IN STD_LOGIC;

	MAP_OUT : OUT memory_map_t
);
END atari_map;

ARCHITECTURE vhdl OF atari_map IS
	constant layout : sdram_layout_t := sdram_layout(low_memory);

	-- settings in the form of the real MMU's pins
	signal mmu_rd4 : std_logic;
	signal mmu_rd5 : std_logic;
	signal mmu_mpd_n : std_logic;
	signal mmu_ren : std_logic;
	signal mmu_be_n : std_logic;
	signal mmu_map_n : std_logic;

	signal mmu_s4_n : std_logic;
	signal mmu_s5_n : std_logic;
	signal mmu_basic : std_logic;
	signal mmu_io : std_logic;
	signal mmu_os : std_logic;
	signal mmu_ci : std_logic;

	signal c000_is_ram : std_logic; -- on the 800
	signal os_rom : std_logic;
	signal rom_area : std_logic;
	signal rom_read : std_logic;
	signal ram_area : std_logic;
	signal ram_access : std_logic;
	signal cart_area : std_logic;
	signal cart_access : std_logic;
	signal ram_fitted : std_logic;
	signal in_bank : std_logic;
	signal base_bank : std_logic_vector(1 downto 0);
	signal in_sdram : std_logic;

	signal io_page : std_logic_vector(7 downto 0); -- $D0xx to $D7xx
	signal vbxe_registers : std_logic;
	signal covox_write : std_logic;

	signal basic_high : std_logic_vector(22 downto 12);
	signal os_high : std_logic_vector(22 downto 12);
	signal ram_high : std_logic_vector(22 downto 12);
BEGIN
	-- The 800 has no PORTB for memory: OS always on, no BASIC and self test inside, and RAM at $C000-$CFFF
	mmu_rd4 <= CART_ENABLE and CART_RD4;
	mmu_rd5 <= CART_ENABLE and CART_RD5;
	mmu_mpd_n <= MPD_N or ATARI800MODE;
	mmu_ren <= PORTB(0) or ATARI800MODE;
	mmu_be_n <= not(BASIC) or ATARI800MODE;
	mmu_map_n <= PORTB(7) or ATARI800MODE or (BANK_ENABLE and not(SELF_TEST_IN_BANK));

	mmu1 : entity work.mmu
	port map (ADDR=>ADDR(15 downto 11), REF_N=>'1', RD4=>mmu_rd4, RD5=>mmu_rd5, MPD_N=>mmu_mpd_n, REN=>mmu_ren,
		BE_N=>mmu_be_n, MAP_N=>mmu_map_n,
		S4_N=>mmu_s4_n, S5_N=>mmu_s5_n, BASIC=>mmu_basic, IO=>mmu_io, OS=>mmu_os, CI=>mmu_ci);

	c000_is_ram <= '1' when ATARI800MODE='1' and ADDR(15 downto 12)=x"C" else '0';
	os_rom <= mmu_os and not(c000_is_ram);
	rom_area <= mmu_basic or os_rom;
	rom_read <= rom_area and not(WRITE_ENABLE) and not(FREEZER_TAKE);
	ram_area <= not(mmu_ci) or c000_is_ram;
	ram_access <= ram_area and ram_fitted and not(FREEZER_TAKE);
	cart_area <= not(mmu_s4_n) or not(mmu_s5_n);
	cart_access <= cart_area and (not(WRITE_ENABLE) or CART_WRITABLE); -- never where the freezer is

	-- RAM
	process(ADDR,ATARI800MODE,RAM_SELECT)
	begin
		ram_fitted <= '1';
		if (ATARI800MODE='1') then
			case RAM_SELECT is
				when ram_800_8k =>
					ram_fitted <= not(ADDR(15) or ADDR(14) or ADDR(13));
				when ram_800_16k =>
					ram_fitted <= not(ADDR(15) or ADDR(14));
				when ram_800_32k =>
					ram_fitted <= not(ADDR(15));
				when ram_800_48k|ram_800_4mb_axlon =>
					ram_fitted <= not(ADDR(15) and ADDR(14));
				when others => -- 52k, all but the chips and the OS
			end case;
		end if;
	end process;

	in_bank <= BANK_ENABLE and ADDR(14) and not(ADDR(15));
	base_bank <= ADDR(15 downto 14);
	in_sdram <= bank_in_sdram(BANK, internal_ram) when in_bank='1' else bank_in_sdram(base_bank, internal_ram);

	-- chips
	process(mmu_io,ADDR)
	begin
		for i in io_page'range loop
			io_page(i) <= '0';
			if (to_integer(unsigned(ADDR(10 downto 8)))=i) then
				io_page(i) <= mmu_io;
			end if;
		end loop;
	end process;

	vbxe_registers <= (io_page(6) or io_page(7)) and VBXE_SWITCH and not(ADDR(8) xor VBXE_REG_BASE) and not(ADDR(7)) and ADDR(6);
	covox_write <= io_page(6) and COVOX_SWITCH and WRITE_ENABLE and not(vbxe_registers);

	-- the address in the memory
	basic_high <= layout.basic(22 downto 13)&ADDR(12) when ROM_IN_RAM='1' else "0000000110"&ADDR(12); -- or 00C000 in ROM
	os_high <= layout.os(22 downto 14)&ADDR(13 downto 12) when ROM_IN_RAM='1' else "000000000"&ADDR(13 downto 12); -- or 000000 in ROM. $5000 is the self test, at 001000
	ram_high <= BANK&ADDR(13 downto 12) when in_bank='1' else "0000000"&ADDR(15 downto 12);


	MAP_OUT.freezer <= FREEZER_TAKE;

	MAP_OUT.ram <= ram_access and not(in_sdram);
	MAP_OUT.sdram <= (ram_access and in_sdram) or (rom_read and ROM_IN_RAM) or cart_access;
	MAP_OUT.rom <= rom_read and not(ROM_IN_RAM);
	MAP_OUT.cart <= cart_access;
	MAP_OUT.memac <= ram_area and not(FREEZER_TAKE);

	MAP_OUT.gtia <= io_page(0);
	MAP_OUT.pokey <= io_page(2) or covox_write;
	MAP_OUT.covox <= covox_write;
	MAP_OUT.pia <= io_page(3);
	MAP_OUT.antic <= io_page(4);
	MAP_OUT.cart_control <= io_page(5) and CART_ENABLE;
	MAP_OUT.vbxe <= vbxe_registers;

	MAP_OUT.last_bus <= (ram_area and not(ram_fitted)) or io_page(1) or (io_page(5) and not(CART_ENABLE))
		or ((io_page(6) or io_page(7)) and not(vbxe_registers));
	MAP_OUT.zero <= '0';

	MAP_OUT.instant <= (ram_area and not(ram_fitted)) or ((rom_area or cart_area) and WRITE_ENABLE)
		or (mmu_io and not(io_page(2)) and not(covox_write));

	MAP_OUT.high <= basic_high when mmu_basic='1' else os_high when os_rom='1' else ram_high;
END vhdl;
