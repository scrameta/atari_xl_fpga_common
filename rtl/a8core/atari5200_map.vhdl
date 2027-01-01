---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- The 5200's memory map, see atari_map
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE work.address_decoder_pkg.all;

ENTITY atari5200_map IS
GENERIC
(
	low_memory : integer := 0;
	internal_ram : integer := 0
);
PORT
(
	ADDR : IN STD_LOGIC_VECTOR(15 downto 0);
	WRITE_ENABLE : IN STD_LOGIC;

	ROM_IN_RAM : IN STD_LOGIC;

	MAP_OUT : OUT memory_map_t
);
END atari5200_map;

ARCHITECTURE vhdl OF atari5200_map IS
	constant sdram_bank_start : integer := first_sdram_bank(internal_ram);
	constant os_base : std_logic_vector(8 downto 0) := sdram_os_base(low_memory);

	signal in_sdram : std_logic;
	signal map_next : memory_map_t;
BEGIN
	in_sdram <= '1' when internal_ram=0 or (sdram_bank_start=0 and ADDR(15 downto 14)/="00") or (sdram_bank_start=1 and ADDR(15)='1') else '0';

	process(ADDR,WRITE_ENABLE,ROM_IN_RAM,in_sdram)
	begin
		map_next <= memory_map_none;
		map_next.atari <= '1';
		map_next.high <= "0000000"&ADDR(15 downto 12);

		case ADDR(15 downto 12) is
			when x"0"|x"1"|x"2"|x"3" =>
				map_next.ram <= not(in_sdram);
				map_next.sdram <= in_sdram;
			when x"4"|x"5"|x"6"|x"7"|x"8"|x"9"|x"A"|x"B" => -- cartridge, which the firmware loads to where RAM would be
				map_next.ram <= not(in_sdram) and not(WRITE_ENABLE);
				map_next.sdram <= in_sdram and not(WRITE_ENABLE);
				map_next.instant <= WRITE_ENABLE;
			when x"C" =>
				map_next.gtia <= '1';
				map_next.instant <= '1';
			when x"D" =>
				map_next.zero <= '1';
				map_next.instant <= '1';
				if (ADDR(11 downto 8)=x"4") then
					map_next.zero <= '0';
					map_next.antic <= '1';
				end if;
			when x"E" =>
				map_next.pokey <= ADDR(11);
				map_next.zero <= not(ADDR(11));
				map_next.instant <= not(ADDR(11));
			when others => -- OS
				map_next.rom <= not(ROM_IN_RAM) and not(WRITE_ENABLE);
				map_next.sdram <= ROM_IN_RAM and not(WRITE_ENABLE);
				map_next.instant <= WRITE_ENABLE;
				map_next.high <= (others=>'0');
				if (ROM_IN_RAM='1') then
					map_next.high <= os_base&"00";
				end if;
		end case;
	end process;

	MAP_OUT <= map_next;
END vhdl;
