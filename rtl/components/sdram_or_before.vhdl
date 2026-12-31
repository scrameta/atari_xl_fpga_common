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

-- Each output is on if any input before it is on, so input 0 has the highest priority.
-- A parallel prefix circuit: log2(width) levels of or gates, where a chain would have width.
ENTITY sdram_or_before IS
GENERIC
(
	width : positive := 8
);
PORT
(
	D : IN STD_LOGIC_VECTOR(width-1 downto 0);
	Q : OUT STD_LOGIC_VECTOR(width-1 downto 0)
);
END sdram_or_before;

ARCHITECTURE vhdl OF sdram_or_before IS
	function levels_of(n : positive) return natural is
		variable levels : natural;
	begin
		levels := 0;
		while (2**levels<n) loop
			levels := levels+1;
		end loop;
		return levels;
	end;
	constant levels : natural := levels_of(width);

	type level_t is array(natural range <>) of std_logic_vector(width-1 downto 0);
	signal level : level_t(0 to levels);
BEGIN
	-- the inputs before each output, moved by one
	first : level(0)(0) <= '0';
	move : for i in 1 to width-1 generate
		level(0)(i) <= D(i-1);
	end generate;

	-- each level: the upper half of each block takes the result of the lower half
	each_level : for s in 0 to levels-1 generate
		each_bit : for i in 0 to width-1 generate
			upper : if (i/2**s) mod 2=1 generate
				level(s+1)(i) <= level(s)(i) or level(s)((i/2**s)*2**s-1);
			end generate;
			lower : if (i/2**s) mod 2=0 generate
				level(s+1)(i) <= level(s)(i);
			end generate;
		end generate;
	end generate;

	Q <= level(levels);
END vhdl;
