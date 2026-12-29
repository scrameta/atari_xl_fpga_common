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

-- Lets the blitter run on memory that is sometimes slow, at the speed that it has on the original VBXE.
--
-- Each free memory slot of the original is counted. The blitter takes a step for each, as soon as its last
-- access is complete. So slots that are missed while it waits for the memory are caught up with later, and it is never
-- faster than the original.
ENTITY vbxe_blitter_slots IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	SLOT : IN STD_LOGIC;                     -- a free slot in this clock
	RUNNING : IN STD_LOGIC;                  -- the blitter has work to do

	-- blitter: in the clock of STEP it gives its next access, and takes the data of the last one
	STEP : OUT STD_LOGIC;
	STEP_ADDR : IN STD_LOGIC_VECTOR(18 downto 0);
	STEP_WRITE : IN STD_LOGIC;
	STEP_DATA : IN STD_LOGIC_VECTOR(7 downto 0);
	LAST_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	BUSY : OUT STD_LOGIC;                    -- an access isn't complete

	-- memory: the request is on for one clock, the rest stays
	REQUEST : OUT STD_LOGIC;
	ADDR : OUT STD_LOGIC_VECTOR(18 downto 0);
	WRITE_ENABLE : OUT STD_LOGIC;
	WRITE_DATA : OUT STD_LOGIC_VECTOR(7 downto 0);
	COMPLETE : IN STD_LOGIC;                 -- one clock, that of the request or later
	READ_DATA : IN STD_LOGIC_VECTOR(7 downto 0)
);
END vbxe_blitter_slots;

ARCHITECTURE vhdl OF vbxe_blitter_slots IS
	signal count_reg, count_next : std_logic_vector(3 downto 0);  -- slots not used yet
	signal busy_reg, busy_next : std_logic;
	signal request_reg, request_next : std_logic;
	signal addr_reg, addr_next : std_logic_vector(18 downto 0);
	signal write_reg, write_next : std_logic;
	signal data_reg, data_next : std_logic_vector(7 downto 0);
	signal last_reg, last_next : std_logic_vector(7 downto 0);
	signal go : std_logic;
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			count_reg <= (others=>'0');
			busy_reg <= '0';
			request_reg <= '0';
			addr_reg <= (others=>'0');
			write_reg <= '0';
			data_reg <= (others=>'0');
			last_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			count_reg <= count_next;
			busy_reg <= busy_next;
			request_reg <= request_next;
			addr_reg <= addr_next;
			write_reg <= write_next;
			data_reg <= data_next;
			last_reg <= last_next;
		end if;
	end process;

	go <= '1' when RUNNING='1' and busy_reg='0' and count_reg/="0000" else '0';

	-- slots
	process(count_reg,RUNNING,SLOT,go)
	begin
		count_next <= count_reg;
		if (RUNNING='0') then
			count_next <= (others=>'0');
		elsif (SLOT='1' and go='0' and count_reg/="1111") then
			count_next <= std_logic_vector(unsigned(count_reg)+1);
		elsif (SLOT='0' and go='1') then
			count_next <= std_logic_vector(unsigned(count_reg)-1);
		end if;
	end process;

	-- access
	busy_next <= go or (busy_reg and not(COMPLETE));
	request_next <= go;
	addr_next <= STEP_ADDR when go='1' else addr_reg;
	write_next <= STEP_WRITE when go='1' else write_reg;
	data_next <= STEP_DATA when go='1' else data_reg;
	last_next <= READ_DATA when (busy_reg and COMPLETE and not(write_reg))='1' else last_reg;

	-- output
	STEP <= go;
	LAST_DATA <= last_reg;
	BUSY <= busy_reg;
	REQUEST <= request_reg;
	ADDR <= addr_reg;
	WRITE_ENABLE <= write_reg;
	WRITE_DATA <= data_reg;
END vhdl;
