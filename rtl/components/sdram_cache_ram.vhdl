---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- The RAM of sdram_cache, written so that it becomes block RAM.
-- One write port and one read port on the same clock. Reading what is written in that clock gives anything.
ENTITY sdram_cache_ram IS
GENERIC
(
	address_width : natural;
	data_width : natural
);
PORT
(
	CLK : IN STD_LOGIC;
	WRITE_ENABLE : IN STD_LOGIC;
	WRITE_ADDR : IN STD_LOGIC_VECTOR(address_width-1 downto 0);
	WRITE_DATA : IN STD_LOGIC_VECTOR(data_width-1 downto 0);
	READ_ADDR : IN STD_LOGIC_VECTOR(address_width-1 downto 0);
	READ_DATA : OUT STD_LOGIC_VECTOR(data_width-1 downto 0)
);
END sdram_cache_ram;

ARCHITECTURE vhdl OF sdram_cache_ram IS
	type mem_t is array(natural range 0 to 2**address_width-1) of std_logic_vector(data_width-1 downto 0);
	signal mem : mem_t;
	attribute ramstyle : string;
	attribute ramstyle of mem : signal is "no_rw_check";
BEGIN
	process(CLK)
	begin
		if (CLK'event and CLK='1') then
			if (WRITE_ENABLE='1') then
				mem(to_integer(unsigned(WRITE_ADDR))) <= WRITE_DATA;
			end if;
			READ_DATA <= mem(to_integer(to_01(unsigned(READ_ADDR))));
			-- synthesis translate_off
			if (WRITE_ENABLE='1' and WRITE_ADDR=READ_ADDR) then
				READ_DATA <= (others=>'X');
			end if;
			-- synthesis translate_on
		end if;
	end process;
END vhdl;
