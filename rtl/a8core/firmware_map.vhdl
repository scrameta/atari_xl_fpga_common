---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- The firmware's memory map: all memories one after the other in 16MB, and no banks.
-- 000000-03FFFF Atari, 4 times. The firmware uses 010000-01FFFF, as its own ROM is at 000000
-- 200000-3FFFFF RAM, up to 2MB
-- 400000-7FFFFF ROM
-- 800000-FFFFFF SDRAM
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE work.address_decoder_pkg.all;

ENTITY firmware_map IS
PORT
(
	ADDR : IN STD_LOGIC_VECTOR(23 downto 0);

	MAP_OUT : OUT memory_map_t -- with atari='1' the rest is from atari_map
);
END firmware_map;

ARCHITECTURE vhdl OF firmware_map IS
	signal map_next : memory_map_t;
BEGIN
	process(ADDR)
	begin
		map_next <= memory_map_none;
		map_next.high <= ADDR(22 downto 12);
		case ADDR(23 downto 21) is
			when "000" =>
				if (ADDR(20 downto 18)="000") then
					map_next.atari <= '1';
				end if; -- else nothing there, so it is never complete
			when "001" =>
				map_next.ram <= '1';
				map_next.high(22 downto 21) <= "00";
			when "010"|"011" =>
				map_next.rom <= '1';
				map_next.high(22) <= '0';
			when others =>
				map_next.sdram <= '1';
		end case;
	end process;

	MAP_OUT <= map_next;
END vhdl;
