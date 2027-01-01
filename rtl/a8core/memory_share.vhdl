---------------------------------------------------------------------------
-- (c) 2013-2027 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
-- One memory for the Atari and other masters. There is one of these for each memory, so masters only wait for each other when
-- they want the same one.
--
-- * The Atari goes first, and straight through: what selects its address is a register.
-- * An access that has started is never interrupted. So the Atari waits for at most one of another master.
-- * Between two accesses of the others there is always room for one of the Atari. And the other way round: when the 6502 asks all
--   the time, as in turbo, the others still get in as soon as its access is complete.
-- * Of the others the lowest number goes first. To connect another master to this memory raise others_count.
LIBRARY ieee;
USE ieee.std_logic_1164.all;
USE work.memory_access_pkg.all;

ENTITY memory_share IS
GENERIC
(
	others_count : positive := 1
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	ATARI_REQUEST : IN memory_request_t; -- one clock, and the rest stays until it is complete
	ATARI_COMPLETE : OUT STD_LOGIC;      -- only to be looked at while the Atari has an access to this memory

	OTHER_REQUEST : IN memory_request_array(0 to others_count-1); -- until complete
	OTHER_COMPLETE : OUT STD_LOGIC_VECTOR(others_count-1 downto 0);

	-- the read data goes to all of them
	MEMORY_REQUEST : OUT memory_request_t;
	MEMORY_COMPLETE : IN STD_LOGIC
);
END memory_share;

ARCHITECTURE vhdl OF memory_share IS
	signal owner_next : std_logic_vector(others_count-1 downto 0); -- which of the others has the memory. At most one
	signal owner_reg : std_logic_vector(others_count-1 downto 0);
	signal other_next : std_logic; -- one of them has
	signal other_reg : std_logic;
	signal other_start_next : std_logic; -- first clock of its access
	signal other_start_reg : std_logic;
	signal atari_waits_next : std_logic; -- it asked while another had the memory
	signal atari_waits_reg : std_logic;
	signal atari_busy_next : std_logic;
	signal atari_busy_reg : std_logic;

	signal atari_start : std_logic;
	signal free : std_logic; -- in the next clock, if the Atari doesn't ask by then
	signal chosen : std_logic_vector(others_count-1 downto 0);
	signal any_chosen : std_logic;
	signal other_access : memory_request_t;
BEGIN
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			owner_reg <= (others=>'0');
			other_reg <= '0';
			other_start_reg <= '0';
			atari_waits_reg <= '0';
			atari_busy_reg <= '0';
		elsif (CLK'event and CLK='1') then
			owner_reg <= owner_next;
			other_reg <= other_next;
			other_start_reg <= other_start_next;
			atari_waits_reg <= atari_waits_next;
			atari_busy_reg <= atari_busy_next;
		end if;
	end process;

	-- the Atari
	atari_start <= (ATARI_REQUEST.request or atari_waits_reg) and not(other_reg);
	atari_waits_next <= (ATARI_REQUEST.request or atari_waits_reg) and other_reg;
	atari_busy_next <= (atari_start or atari_busy_reg) and not(MEMORY_COMPLETE);

	-- the others
	free <= not(other_reg) and not(atari_busy_next);

	process(OTHER_REQUEST)
		variable found : std_logic;
	begin
		found := '0';
		for i in 0 to others_count-1 loop
			chosen(i) <= OTHER_REQUEST(i).request and not(found);
			found := found or OTHER_REQUEST(i).request;
		end loop;
		any_chosen <= found;
	end process;

	process(owner_reg,other_reg,free,chosen,any_chosen,MEMORY_COMPLETE)
	begin
		owner_next <= owner_reg;
		other_next <= other_reg;
		other_start_next <= '0';
		if (free='1') then
			owner_next <= chosen;
			other_next <= any_chosen;
			other_start_next <= any_chosen;
		elsif (other_reg='1' and MEMORY_COMPLETE='1') then
			owner_next <= (others=>'0');
			other_next <= '0';
		end if;
	end process;

	process(OTHER_REQUEST,owner_reg)
	begin
		other_access <= OTHER_REQUEST(0);
		for i in 1 to others_count-1 loop
			if (owner_reg(i)='1') then
				other_access <= OTHER_REQUEST(i);
			end if;
		end loop;
	end process;

	-- to the memory
	process(ATARI_REQUEST,atari_start,other_access,other_start_reg,other_reg)
	begin
		MEMORY_REQUEST <= ATARI_REQUEST;
		if (other_reg='1') then
			MEMORY_REQUEST <= other_access;
		end if;
		MEMORY_REQUEST.request <= atari_start or other_start_reg;
	end process;

	-- output
	ATARI_COMPLETE <= MEMORY_COMPLETE and not(other_reg);
	complete_each : for i in 0 to others_count-1 generate
		OTHER_COMPLETE(i) <= MEMORY_COMPLETE and owner_reg(i);
	end generate;
END vhdl;
