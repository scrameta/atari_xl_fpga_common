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

-- One port of sdram_multiport: the request being done, the one after it, and how long it has waited.
ENTITY sdram_port IS
GENERIC
(
	max_wait : natural := 32          -- in clocks, up to 255
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	REQ : IN sdram_request_t;
	READY : OUT STD_LOGIC;

	GRANT : IN STD_LOGIC;             -- a word of HEAD is done in this clock
	HEAD : OUT sdram_request_t;       -- being done. addr is that of the next word
	FOLLOWING : OUT sdram_request_t;  -- after that
	AGED : OUT STD_LOGIC              -- waited for too long
);
END sdram_port;

ARCHITECTURE vhdl OF sdram_port IS
	signal head_reg, head_next : sdram_request_t;
	signal wait_reg, wait_next : sdram_request_t;
	signal beat_reg, beat_next : std_logic_vector(2 downto 0);  -- word of a read
	signal age_reg, age_next : std_logic_vector(7 downto 0);
	signal aged_reg, aged_next : std_logic;

	signal last : std_logic;
	signal advance : std_logic;                                 -- HEAD is free in the next clock
	signal word_plus1 : std_logic_vector(2 downto 0);
	signal word_wrapped : std_logic_vector(2 downto 0);
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			head_reg <= sdram_request_none;
			wait_reg <= sdram_request_none;
			beat_reg <= (others=>'0');
			age_reg <= (others=>'0');
			aged_reg <= '0';
		elsif (CLK'event and CLK='1') then
			head_reg <= head_next;
			wait_reg <= wait_next;
			beat_reg <= beat_next;
			age_reg <= age_next;
			aged_reg <= aged_next;
		end if;
	end process;

	last <= '1' when head_reg.write='1' or beat_reg=head_reg.len else '0';
	advance <= not(head_reg.valid) or (GRANT and last);

	-- the next word of a read, wrapped in its block
	word_plus1 <= std_logic_vector(unsigned(head_reg.addr(4 downto 2))+1);
	word_wrapped <= (word_plus1 and head_reg.len) or (head_reg.addr(4 downto 2) and not(head_reg.len));

	-- queue
	process(head_reg,wait_reg,beat_reg,advance,GRANT,REQ,word_wrapped)
	begin
		head_next <= head_reg;
		wait_next <= wait_reg;
		beat_next <= beat_reg;

		if (advance='1') then
			beat_next <= (others=>'0');
			if (wait_reg.valid='1') then
				head_next <= wait_reg;
				wait_next.valid <= '0';
			else
				head_next <= REQ;
			end if;
		else
			if (GRANT='1') then
				beat_next <= std_logic_vector(unsigned(beat_reg)+1);
				head_next.addr(4 downto 2) <= word_wrapped;
			end if;
			if (wait_reg.valid='0') then
				wait_next <= REQ;
			end if;
		end if;
	end process;

	-- age
	process(age_reg,aged_reg,advance)
	begin
		age_next <= age_reg;
		aged_next <= aged_reg;

		if (advance='1') then
			age_next <= (others=>'0');
			aged_next <= '0';
		else
			if (age_reg/=X"FF") then
				age_next <= std_logic_vector(unsigned(age_reg)+1);
			end if;
			if (unsigned(age_reg)>=max_wait) then
				aged_next <= '1';
			end if;
		end if;
	end process;

	-- output
	READY <= not(wait_reg.valid);
	HEAD <= head_reg;
	FOLLOWING <= wait_reg;
	AGED <= aged_reg;
END vhdl;
