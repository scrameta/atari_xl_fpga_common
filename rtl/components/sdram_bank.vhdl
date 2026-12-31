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

-- The state of one bank: which row is open, and the timers that say what it can do now.
ENTITY sdram_bank IS
GENERIC
(
	t_rcd : natural;
	t_rp : natural;
	t_ras : natural;
	t_rc : natural;
	t_rfc : natural;
	t_write_pre : natural
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	-- commands in this clock
	ROW_CHANGE : IN STD_LOGIC;                       -- precharge if a row is open, else activate
	ROW_SLOT : IN STD_LOGIC;                         -- ... in this half of the clock
	ROW_ADDR : IN STD_LOGIC_VECTOR(12 downto 0);
	COLUMN_WRITE : IN STD_LOGIC;
	PRECHARGE_ALL : IN STD_LOGIC;                    -- in the first half, as is refresh
	REFRESH : IN STD_LOGIC;

	-- the time between activates of any bank
	RRD_ZERO : IN STD_LOGIC;
	RRD_ONE : IN STD_LOGIC;

	ROW_OPEN : OUT STD_LOGIC;
	ROW : OUT STD_LOGIC_VECTOR(12 downto 0);
	COLUMN_READY : OUT STD_LOGIC;                    -- a read or write can be now
	ROW_READY : OUT STD_LOGIC;                       -- a precharge or activate can be in this clock
	ROW_LATE : OUT STD_LOGIC;                        -- ... but only in the second half
	PRECHARGE_READY : OUT STD_LOGIC;
	ACTIVATE_READY : OUT STD_LOGIC                   -- a refresh too
);
END sdram_bank;

ARCHITECTURE vhdl OF sdram_bank IS
	signal open_reg, open_next : std_logic;
	signal row_reg, row_next : std_logic_vector(12 downto 0);

	signal activate : std_logic;
	signal precharge : std_logic;

	signal col_zero : std_logic;                     -- until a read or write
	signal col_value : std_logic_vector(3 downto 0);

	signal act_load : std_logic;                     -- until an activate, or a refresh
	signal activate_value : std_logic_vector(3 downto 0);
	signal precharge_value : std_logic_vector(3 downto 0);
	signal act_value : std_logic_vector(3 downto 0);
	signal act_zero, act_one : std_logic;

	signal pre_load : std_logic;                     -- until a precharge
	signal open_value : std_logic_vector(3 downto 0);
	signal pre_value : std_logic_vector(3 downto 0);
	signal pre_zero, pre_one : std_logic;
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			open_reg <= '0';
			row_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			open_reg <= open_next;
			row_reg <= row_next;
		end if;
	end process;

	activate <= ROW_CHANGE and not(open_reg);
	precharge <= ROW_CHANGE and open_reg;

	open_next <= (open_reg or activate) and not(precharge or PRECHARGE_ALL);
	row_next <= ROW_ADDR when activate='1' else row_reg;

	-- activate to read or write
	col_value <= sdram_left(t_rcd,1) when ROW_SLOT='1' else sdram_left(t_rcd,0);

	col_timer : entity work.sdram_timer
	PORT MAP(CLK=>CLK, RESET_N=>RESET_N, LOAD=>activate, LOAD_VALUE=>col_value, ZERO=>col_zero, ONE=>open);

	-- activate to activate, precharge to activate, refresh to activate
	act_load <= ROW_CHANGE or PRECHARGE_ALL or REFRESH;

	activate_value <= sdram_left(t_rc,1) when ROW_SLOT='1' else sdram_left(t_rc,0);
	precharge_value <= sdram_left(t_rp,1) when ROW_SLOT='1' else sdram_left(t_rp,0);
	act_value <=
		sdram_left(t_rfc,0) when REFRESH='1' else
		activate_value when activate='1' else
		precharge_value;                             -- ROW_SLOT is 0 for precharge all

	act_timer : entity work.sdram_timer
	PORT MAP(CLK=>CLK, RESET_N=>RESET_N, LOAD=>act_load, LOAD_VALUE=>act_value, ZERO=>act_zero, ONE=>act_one);

	-- activate to precharge, write to precharge. A read needs 2, which is always over in the next clock.
	pre_load <= activate or COLUMN_WRITE;

	open_value <= sdram_left(t_ras,1) when ROW_SLOT='1' else sdram_left(t_ras,0);
	pre_value <= open_value when activate='1' else sdram_left(t_write_pre,0);

	pre_timer : entity work.sdram_timer
	PORT MAP(CLK=>CLK, RESET_N=>RESET_N, LOAD=>pre_load, LOAD_VALUE=>pre_value, ZERO=>pre_zero, ONE=>pre_one);

	-- output
	process(open_reg,pre_zero,pre_one,act_zero,act_one,RRD_ZERO,RRD_ONE)
	begin
		if (open_reg='1') then
			ROW_READY <= pre_zero or pre_one;
			ROW_LATE <= pre_one;
		else
			ROW_READY <= (act_zero or act_one) and (RRD_ZERO or RRD_ONE);
			ROW_LATE <= act_one or RRD_ONE;
		end if;
	end process;

	ROW_OPEN <= open_reg;
	ROW <= row_reg;
	COLUMN_READY <= col_zero;
	PRECHARGE_READY <= pre_zero;
	ACTIVATE_READY <= act_zero;
END vhdl;
