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

-- Which 16 byte blocks of one of VBXE's streams (overlay, XDL or colour map) are here, and which to load.
--
-- A stream reads one byte after the other. The block that it reads and the one after that are kept. The data itself is
-- in the RAM of vbxe_sdram_display: block 0 for even blocks of the memory, block 1 for odd ones.
ENTITY vbxe_sdram_stream IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	ENABLE : IN STD_LOGIC;                             -- may load
	DROP : IN STD_LOGIC;                               -- forget both blocks, so that they are read again
	NEXT_BLOCK : IN STD_LOGIC_VECTOR(18 downto 4);     -- where the stream is

	-- is this block here? In the same clock
	CHECK_BLOCK : IN STD_LOGIC_VECTOR(18 downto 4);
	CHECK_HERE : OUT STD_LOGIC;

	-- load
	LOAD : OUT STD_LOGIC;                              -- until taken
	LOAD_BLOCK : OUT STD_LOGIC_VECTOR(18 downto 4);
	LOAD_TAKEN : IN STD_LOGIC;
	LOADED : IN STD_LOGIC_VECTOR(1 downto 0)           -- the last word of block 0 or 1 is written to the RAM in this clock
);
END vbxe_sdram_stream;

ARCHITECTURE vhdl OF vbxe_sdram_stream IS
	type tags_t is array(0 to 1) of std_logic_vector(18 downto 5);
	signal tag_reg, tag_next : tags_t;
	signal here_reg, here_next : std_logic_vector(1 downto 0);
	signal loading_reg, loading_next : std_logic_vector(1 downto 0);
	signal ask_reg, ask_next : std_logic;
	signal ask_odd_reg, ask_odd_next : std_logic;                    -- for block 1

	signal wanted : tags_t;
	signal missing : std_logic_vector(1 downto 0);
	signal start : std_logic_vector(1 downto 0);                     -- load this block
	signal match : std_logic_vector(1 downto 0);
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			tag_reg <= (others=>(others=>'0'));
			here_reg <= "00";
			loading_reg <= "00";
			ask_reg <= '0';
			ask_odd_reg <= '0';
		elsif (CLK'event and CLK='1') then
			tag_reg <= tag_next;
			here_reg <= here_next;
			loading_reg <= loading_next;
			ask_reg <= ask_next;
			ask_odd_reg <= ask_odd_next;
		end if;
	end process;

	-- the block where the stream is, and the next
	wanted(0) <= std_logic_vector(unsigned(NEXT_BLOCK(18 downto 5))+1) when NEXT_BLOCK(4)='1' else NEXT_BLOCK(18 downto 5);
	wanted(1) <= NEXT_BLOCK(18 downto 5);

	blocks : for b in 0 to 1 generate
		missing(b) <= '0' when tag_reg(b)=wanted(b) and (here_reg(b) or loading_reg(b))='1' else '1';
		tag_next(b) <= wanted(b) when start(b)='1' else tag_reg(b);
		here_next(b) <= LOADED(b) or (here_reg(b) and not(start(b)) and not(DROP));
		loading_next(b) <= start(b) or (loading_reg(b) and not(LOADED(b)));
		match(b) <= here_reg(b) when tag_reg(b)=CHECK_BLOCK(18 downto 5) else '0';
	end generate;

	-- one load at a time is asked for, that of the block where the stream is first
	process(ENABLE,ask_reg,NEXT_BLOCK,missing,loading_reg)
	begin
		start <= "00";
		if (ENABLE='1' and ask_reg='0') then
			if (NEXT_BLOCK(4)='0') then
				start(0) <= missing(0) and not(loading_reg(0));
				start(1) <= missing(1) and not(missing(0)) and not(loading_reg(1));
			else
				start(1) <= missing(1) and not(loading_reg(1));
				start(0) <= missing(0) and not(missing(1)) and not(loading_reg(0));
			end if;
		end if;
	end process;

	ask_next <= start(0) or start(1) or (ask_reg and not(LOAD_TAKEN));
	ask_odd_next <= start(1) or (ask_odd_reg and not(start(0)));

	-- output
	CHECK_HERE <= match(1) when CHECK_BLOCK(4)='1' else match(0);
	LOAD <= ask_reg;
	LOAD_BLOCK <= tag_reg(1)&'1' when ask_odd_reg='1' else tag_reg(0)&'0';
END vhdl;
