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
use work.sdram_pkg.all;

-- Two users of one port of sdram_multiport. B goes first, but waits until A has all the words that it asked for.
-- Meant for an A and B that are rarely used at the same time, as both are for the same master.
-- Each may have one read on its way, but A may write meanwhile.
ENTITY sdram_share IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	A_REQ : IN sdram_request_t;
	A_RSP : OUT sdram_response_t;
	B_REQ : IN sdram_request_t;              -- held until ready. Reads one word
	B_RSP : OUT sdram_response_t;

	REQ : OUT sdram_request_t;
	RSP : IN sdram_response_t
);
END sdram_share;

ARCHITECTURE vhdl OF sdram_share IS
	signal words_reg, words_next : std_logic_vector(3 downto 0);  -- that A still gets
	signal reading_reg, reading_next : std_logic;                 -- B still gets a word
	signal a_done : std_logic;
	signal b_turn : std_logic;
	signal a_ready, b_ready : std_logic;
	signal a_read : std_logic;
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			words_reg <= (others=>'0');
			reading_reg <= '0';
		elsif (CLK'event and CLK='1') then
			words_reg <= words_next;
			reading_reg <= reading_next;
		end if;
	end process;

	a_done <= '1' when words_reg="0000" else '0';
	b_turn <= B_REQ.valid or reading_reg;
	a_ready <= RSP.ready and not(b_turn);
	b_ready <= RSP.ready and a_done and not(reading_reg);

	-- reads on their way
	a_read <= A_REQ.valid and a_ready and not(A_REQ.write);

	process(words_reg,a_read,A_REQ,RSP,reading_reg)
	begin
		words_next <= words_reg;
		if (a_read='1') then
			words_next <= std_logic_vector(resize(unsigned(A_REQ.len),4)+1);
		elsif (RSP.rvalid='1' and reading_reg='0') then
			words_next <= std_logic_vector(unsigned(words_reg)-1);
		end if;
	end process;

	reading_next <= (B_REQ.valid and b_ready and not(B_REQ.write)) or (reading_reg and not(RSP.rvalid));

	-- to the port
	process(b_turn,A_REQ,B_REQ,a_done,reading_reg)
	begin
		REQ <= A_REQ;
		if (b_turn='1') then
			REQ <= B_REQ;
			REQ.valid <= B_REQ.valid and a_done and not(reading_reg);
		end if;
	end process;

	A_RSP.ready <= a_ready;
	A_RSP.rvalid <= RSP.rvalid and not(reading_reg);
	A_RSP.rdata <= RSP.rdata;
	B_RSP.ready <= b_ready;
	B_RSP.rvalid <= RSP.rvalid and reading_reg;
	B_RSP.rdata <= RSP.rdata;
END vhdl;
