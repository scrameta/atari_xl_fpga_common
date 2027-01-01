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
USE work.address_decoder_pkg.all;

ENTITY atari_map IS
GENERIC
(
	low_memory : integer := 0;
	internal_ram : integer := 0;
	covox : integer := 0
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
	FREEZER_TAKE : IN STD_LOGIC;
	BANK : IN STD_LOGIC_VECTOR(8 downto 0); -- at $4000-$7FFF
	BANK_ENABLE : IN STD_LOGIC; -- for this master
	SELF_TEST_IN_BANK : IN STD_LOGIC;

	MAP_OUT : OUT memory_map_t
);
END atari_map;

ARCHITECTURE vhdl OF atari_map IS
	constant sdram_bank_start : integer := first_sdram_bank(internal_ram);
	constant basic_base : std_logic_vector(9 downto 0) := sdram_basic_base(low_memory);
	constant os_base : std_logic_vector(8 downto 0) := sdram_os_base(low_memory);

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
	signal cart_read : std_logic;
	signal ram_fitted : std_logic;
	signal ram_bank_in_sdram : std_logic;
	signal base_in_sdram : std_logic;
	signal in_bank : std_logic;
	signal in_sdram : std_logic;

	signal io_page : std_logic_vector(7 downto 0); -- $D0xx to $D7xx
	signal vbxe_registers : std_logic;
	signal covox_write : std_logic;

	signal basic_high : std_logic_vector(22 downto 12);
	signal os_high : std_logic_vector(22 downto 12);
	signal ram_high : std_logic_vector(22 downto 12);

	function any_from(data : std_logic_vector; first : integer) return std_logic is
		variable res : std_logic := '0';
	begin
		for i in data'range loop
			if (i >= first) then
				res := res or data(i);
			end if;
		end loop;
		return res;
	end any_from;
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
	cart_read <= cart_area and not(WRITE_ENABLE); -- never where the freezer is

	-- RAM
	process(ADDR,ATARI800MODE,RAM_SELECT)
	begin
		ram_fitted <= '1';
		if (ATARI800MODE='1') then
			case RAM_SELECT is
				when "000" => -- 8k
					ram_fitted <= not(ADDR(15) or ADDR(14) or ADDR(13));
				when "001" => -- 16k
					ram_fitted <= not(ADDR(15) or ADDR(14));
				when "010" => -- 32k
					ram_fitted <= not(ADDR(15));
				when "011"|"101" => -- 48k, and 4MB Axlon with 48k of base RAM
					ram_fitted <= not(ADDR(15) and ADDR(14));
				when others => -- 52k. We have 64k here, but it is hidden
			end case;
		end if;
	end process;

	in_bank <= BANK_ENABLE and ADDR(14) and not(ADDR(15));
	ram_bank_in_sdram <= '1' when internal_ram=0 else any_from(BANK, sdram_bank_start);
	base_in_sdram <= '1' when internal_ram=0 else any_from(ADDR(15 downto 14), sdram_bank_start+14);
	in_sdram <= ram_bank_in_sdram when in_bank='1' else base_in_sdram;

	-- chips
	process(mmu_io,ADDR)
	begin
		for i in 0 to 7 loop
			io_page(i) <= '0';
		end loop;
		case ADDR(10 downto 8) is
			when "000" => io_page(0) <= mmu_io;
			when "001" => io_page(1) <= mmu_io;
			when "010" => io_page(2) <= mmu_io;
			when "011" => io_page(3) <= mmu_io;
			when "100" => io_page(4) <= mmu_io;
			when "101" => io_page(5) <= mmu_io;
			when "110" => io_page(6) <= mmu_io;
			when others => io_page(7) <= mmu_io;
		end case;
	end process;

	vbxe_registers <= (io_page(6) or io_page(7)) and VBXE_SWITCH and not(ADDR(8) xor VBXE_REG_BASE) and not(ADDR(7)) and ADDR(6);
	covox_write <= io_page(6) and COVOX_SWITCH and WRITE_ENABLE and not(vbxe_registers) when covox=1 else '0';

	-- the address in the memory
	basic_high <= basic_base&ADDR(12) when ROM_IN_RAM='1' else "0000000110"&ADDR(12); -- x0C000 based 8k
	os_high <= os_base&ADDR(13 downto 12) when ROM_IN_RAM='1' else "000000000"&ADDR(13 downto 12); -- x00000 based 16k, with the self test at x01000
	ram_high <= BANK&ADDR(13 downto 12) when in_bank='1' else "0000000"&ADDR(15 downto 12);

	MAP_OUT.atari <= '1';

	MAP_OUT.freezer <= FREEZER_TAKE;

	MAP_OUT.ram <= ram_access and not(in_sdram);
	MAP_OUT.sdram <= (ram_access and in_sdram) or (rom_read and ROM_IN_RAM) or cart_read;
	MAP_OUT.rom <= rom_read and not(ROM_IN_RAM);
	MAP_OUT.cart <= cart_read;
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
