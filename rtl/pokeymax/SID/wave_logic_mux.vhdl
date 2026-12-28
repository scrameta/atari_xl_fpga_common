---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
--
-- The two SIDs take turns to use one SID_wave_logic, which has registers before and after it.
-- A request is answered 2 or 3 clocks later. It and its inputs must hold until READY.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY SID_wave_logic_mux IS
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	SIDTYPE : IN STD_LOGIC_VECTOR(1 downto 0);         -- 0=8580, 1=6581
	REQUEST : IN STD_LOGIC_VECTOR(1 downto 0);
	OSC1 : IN STD_LOGIC_VECTOR(11 downto 0);
	OSC2 : IN STD_LOGIC_VECTOR(11 downto 0);
	WAVESELECT1 : IN STD_LOGIC_VECTOR(2 downto 0);
	WAVESELECT2 : IN STD_LOGIC_VECTOR(2 downto 0);

	READY : OUT STD_LOGIC_VECTOR(1 downto 0);          -- for one clock, with WAVE
	WAVE : OUT STD_LOGIC_VECTOR(7 downto 0)
);
END SID_wave_logic_mux;

ARCHITECTURE vhdl OF SID_wave_logic_mux IS
	signal turn_reg : std_logic;
	signal turn_next : std_logic;

	-- into the logic
	signal busy_reg : std_logic_vector(1 downto 0);    -- whose it is
	signal busy_next : std_logic_vector(1 downto 0);
	signal type_reg : std_logic;
	signal type_next : std_logic;
	signal osc_reg : std_logic_vector(11 downto 0);
	signal osc_next : std_logic_vector(11 downto 0);
	signal select_reg : std_logic_vector(2 downto 0);
	signal select_next : std_logic_vector(2 downto 0);

	-- out of the logic
	signal ready_reg : std_logic_vector(1 downto 0);
	signal ready_next : std_logic_vector(1 downto 0);
	signal wave_reg : std_logic_vector(7 downto 0);
	signal wave_next : std_logic_vector(7 downto 0);
BEGIN
	-- register
	process(CLK, RESET_N)
	begin
		if (RESET_N='0') then
			turn_reg <= '0';
			busy_reg <= (others=>'0');
			type_reg <= '0';
			osc_reg <= (others=>'0');
			select_reg <= (others=>'0');
			ready_reg <= (others=>'0');
			wave_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			turn_reg <= turn_next;
			busy_reg <= busy_next;
			type_reg <= type_next;
			osc_reg <= osc_next;
			select_reg <= select_next;
			ready_reg <= ready_next;
			wave_reg <= wave_next;
		end if;
	end process;

	turn_next <= not(turn_reg);

	-- the request is still up in the clock of READY: it isn't a new one
	process(turn_reg, REQUEST, ready_reg, busy_reg, SIDTYPE, OSC1, OSC2, WAVESELECT1, WAVESELECT2)
	begin
		busy_next <= (others=>'0');

		if (turn_reg='0') then
			busy_next(0) <= REQUEST(0) and not(busy_reg(0) or ready_reg(0));
			type_next <= SIDTYPE(0);
			osc_next <= OSC1;
			select_next <= WAVESELECT1;
		else
			busy_next(1) <= REQUEST(1) and not(busy_reg(1) or ready_reg(1));
			type_next <= SIDTYPE(1);
			osc_next <= OSC2;
			select_next <= WAVESELECT2;
		end if;
	end process;

	logic : entity work.SID_wave_logic
	PORT MAP
	(
		SIDTYPE => type_reg,
		WAVESELECT => select_reg,
		OSC => osc_reg,

		WAVE => wave_next
	);

	ready_next <= busy_reg;

	-- output
	READY <= ready_reg;
	WAVE <= wave_reg;

END vhdl;
