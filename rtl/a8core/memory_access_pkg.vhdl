---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- An access to one of the memories (SDRAM, RAM or ROM) by one of its masters: the Atari, which is ANTIC, the 6502 and the rest of
-- address_decoder, or the firmware. The request is high for one clock from the Atari, and until complete from the others.
LIBRARY ieee;
USE ieee.std_logic_1164.all;

PACKAGE memory_access_pkg IS
	type memory_request_t is record
		request : std_logic;
		write_enable : std_logic;
		addr : std_logic_vector(22 downto 0); -- of a byte
		write_data : std_logic_vector(31 downto 0);
		width : std_logic_vector(2 downto 0); -- 32,16,8 bits
	end record;
	type memory_request_array is array(natural range <>) of memory_request_t;

	constant width_8 : std_logic_vector(2 downto 0) := "001";
	constant memory_request_none : memory_request_t := (request=>'0', write_enable=>'0', addr=>(others=>'0'), write_data=>(others=>'0'), width=>width_8);
END memory_access_pkg;
