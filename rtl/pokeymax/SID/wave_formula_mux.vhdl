---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
--
-- The two SIDs take turns to use one SID_wave_formula, with SID_wave_constants. In place of
-- SID_wave_logic_mux: much smaller, but not exact and slower.
-- A request is answered 15 clocks later (9 with 2 bits per clock) if the other SID isn't using it.
-- It and its inputs must hold until READY.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY SID_wave_formula_mux IS
GENERIC
(
	bits : integer := 1                                -- per clock: 1 or 2
);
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
END SID_wave_formula_mux;

ARCHITECTURE vhdl OF SID_wave_formula_mux IS
	signal busy_reg : std_logic;
	signal busy_next : std_logic;
	signal owner_reg : std_logic;                      -- whose it is, or was last
	signal owner_next : std_logic;

	signal sidtype_mux : std_logic;
	signal osc_mux : std_logic_vector(11 downto 0);
	signal select_mux : std_logic_vector(2 downto 0);
	signal formula_ready : std_logic;

	signal fade : std_logic_vector(1 downto 0);
	signal below_nearest : std_logic;
	signal above_nearest : std_logic;
	signal limit_falls : std_logic;
	signal limit : std_logic_vector(5 downto 0);
BEGIN
	-- register
	process(CLK, RESET_N)
	begin
		if (RESET_N='0') then
			busy_reg <= '0';
			owner_reg <= '0';
		elsif (CLK'event and CLK='1') then
			busy_reg <= busy_next;
			owner_reg <= owner_next;
		end if;
	end process;

	process(busy_reg, owner_reg, REQUEST, formula_ready)
	begin
		busy_next <= busy_reg and not(formula_ready);
		owner_next <= owner_reg;

		if (busy_reg='0') then
			busy_next <= REQUEST(0) or REQUEST(1);
			-- if both ask then the other one than last time
			if (owner_reg='0') then
				owner_next <= REQUEST(1);
			else
				owner_next <= not(REQUEST(0));
			end if;
		end if;
	end process;

	process(owner_reg, SIDTYPE, OSC1, OSC2, WAVESELECT1, WAVESELECT2)
	begin
		if (owner_reg='0') then
			sidtype_mux <= SIDTYPE(0);
			osc_mux <= OSC1;
			select_mux <= WAVESELECT1;
		else
			sidtype_mux <= SIDTYPE(1);
			osc_mux <= OSC2;
			select_mux <= WAVESELECT2;
		end if;
	end process;

	constants : entity work.SID_wave_constants
	PORT MAP
	(
		SIDTYPE => sidtype_mux,
		WAVESELECT => select_mux,

		FADE => fade,
		BELOW_NEAREST => below_nearest,
		ABOVE_NEAREST => above_nearest,
		LIMIT_FALLS => limit_falls,
		LIMIT => limit
	);

	formula : entity work.SID_wave_formula
	GENERIC MAP
	(
		bits => bits
	)
	PORT MAP
	(
		CLK => CLK,
		RESET_N => RESET_N,

		SIDTYPE => sidtype_mux,
		WAVESELECT => select_mux,
		OSC => osc_mux,

		FADE => fade,
		BELOW_NEAREST => below_nearest,
		ABOVE_NEAREST => above_nearest,
		LIMIT_FALLS => limit_falls,
		LIMIT => limit,

		REQUEST => busy_reg,
		READY => formula_ready,
		WAVE => WAVE
	);

	-- output
	READY(0) <= formula_ready and not(owner_reg);
	READY(1) <= formula_ready and owner_reg;
END vhdl;
