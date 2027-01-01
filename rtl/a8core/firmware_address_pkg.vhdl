---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- The firmware's addresses, which are the same for the STM32 and the ZPU: a window for each memory and one for the Atari.
-- They are in blocks of 32MB. In bytes here, in brackets in the 16 bit words of the STM32's side:
-- 00000000-0FFFFFFF (00000000) SDRAM. The decoder has the first 8MB
-- 10000000-11FFFFFF (08000000) SRAM1, with VBXE's RAM. Reserved: VBXE has it directly and it isn't connected here. Uses could be
--                              screenshots, and to clear it at a cold reset
-- 12000000-13FFFFFF (09000000) SRAM2, the Atari's RAM outside of SDRAM: this chip, or block RAM. Up to 2MB
-- 14000000-15FFFFFF (0A000000) ROM, up to 4MB
-- 7E000000-7E01FFFF (3F000000) the Atari, with 16 bits for each of its bytes. 7-0 are the byte, and when read 15-8 are what was
--                              last written to the chip there
-- Where there is nothing an access is complete at once: a write does nothing, and what is read has no meaning.
LIBRARY ieee;
USE ieee.std_logic_1164.all;

PACKAGE firmware_address_pkg IS
	subtype firmware_address_t is std_logic_vector(30 downto 0); -- of a byte

	constant block_sram1 : std_logic_vector(5 downto 0) := "001000"; -- bits 30-25
	constant block_sram2 : std_logic_vector(5 downto 0) := "001001";
	constant block_rom : std_logic_vector(5 downto 0) := "001010";
	constant block_fixed : std_logic_vector(5 downto 0) := "111111"; -- the Atari in the first 128K, and the board's own registers

	-- The ZPU only has 24 address bits, so it has the windows in its own places:
	-- 010000-01FFFF the Atari with its bytes one after the other, and again at 020000. The ZPU's own memory is at 000000
	-- 200000-3FFFFF SRAM2
	-- 400000-7FFFFF ROM
	-- 800000-FFFFFF SDRAM
	function zpu_address(addr : std_logic_vector(23 downto 0)) return std_logic_vector;
END firmware_address_pkg;

PACKAGE BODY firmware_address_pkg IS
	function zpu_address(addr : std_logic_vector(23 downto 0)) return std_logic_vector is
		variable res : firmware_address_t := (others=>'0');
	begin
		if (addr(23)='1') then
			res(22 downto 0) := addr(22 downto 0);
		elsif (addr(22)='1') then
			res(30 downto 25) := block_rom;
			res(21 downto 0) := addr(21 downto 0);
		elsif (addr(21)='1') then
			res(30 downto 25) := block_sram2;
			res(20 downto 0) := addr(20 downto 0);
		else
			res(30 downto 25) := block_fixed;
			res(19 downto 17) := addr(20 downto 18); -- there is nothing
			res(16 downto 1) := addr(15 downto 0);
		end if;
		return res;
	end zpu_address;
END firmware_address_pkg;
