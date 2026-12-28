---------------------------------------------------------------------------
-- (c) 2026 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
--
-- The combined waves of the SID from a formula, 1 or 2 bits per clock, lowest first.
--
-- The generators drive one bus through weak pull ups and strong pull downs, so each source bit that
-- is 0 pulls on the bits around it. An output bit is 1 if its source bit is 1 and
--   pull from below + pull from above <= limit
-- Below: 16 for each 0, which fades by a factor for each bit further up (or only the nearest 0 counts).
-- Above: 16 for each 0 (or 8, 4, 2, 1 for the nearest 0 at 1, 2, 3, 4 bits up).
-- The limit can go down by 1 for each bit up.
--
-- The 0s above are counted at the start, and taken off the limit. It gets 16 back for each one passed.
--
-- READY is 13 clocks (7 with 2 bits per clock) after a REQUEST is seen, with WAVE. The inputs must
-- hold until then.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;

ENTITY SID_wave_formula IS
GENERIC
(
	bits : integer := 1                                -- per clock: 1 or 2
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	SIDTYPE : IN STD_LOGIC;                            -- 0=8580, 1=6581
	WAVESELECT : IN STD_LOGIC_VECTOR(2 downto 0);      -- pulse, sawtooth, triangle: two or more of them
	OSC : IN STD_LOGIC_VECTOR(11 downto 0);

	-- constants, see SID_wave_constants
	FADE : IN STD_LOGIC_VECTOR(1 downto 0);            -- 00=5/8, 01=3/4, 10=7/8, 11=15/16
	BELOW_NEAREST : IN STD_LOGIC;                      -- only the nearest 0 below counts
	ABOVE_NEAREST : IN STD_LOGIC;                      -- only the nearest 0 above counts
	LIMIT_FALLS : IN STD_LOGIC;
	LIMIT : IN STD_LOGIC_VECTOR(5 downto 0);           -- for bit 0

	REQUEST : IN STD_LOGIC;
	READY : OUT STD_LOGIC;                             -- for one clock
	WAVE : OUT STD_LOGIC_VECTOR(7 downto 0)
);
END SID_wave_formula;

ARCHITECTURE vhdl OF SID_wave_formula IS
	signal count_reg : unsigned(3 downto 0);           -- clocks to go, 0 at rest
	signal count_next : unsigned(3 downto 0);
	signal ready_reg : std_logic;
	signal ready_next : std_logic;

	signal source : std_logic_vector(11 downto 0);
	signal source_reg : std_logic_vector(11 downto 0); -- the next to do is bit 0
	signal source_next : std_logic_vector(11 downto 0);
	signal zeros : unsigned(3 downto 0);

	type below_type is array(0 to bits) of unsigned(5 downto 0);
	signal below : below_type;                         -- at each bit of this clock, and after them
	signal below_reg : unsigned(5 downto 0);
	signal below_next : unsigned(5 downto 0);
	type limits_type is array(0 to bits) of signed(8 downto 0);
	signal limits : limits_type;
	signal limit_reg : signed(8 downto 0);             -- less 16 for each 0 above
	signal limit_next : signed(8 downto 0);

	signal wave_bits : std_logic_vector(bits-1 downto 0);
	signal wave_reg : std_logic_vector(7 downto 0);
	signal wave_next : std_logic_vector(7 downto 0);
BEGIN
	-- register
	process(CLK, RESET_N)
	begin
		if (RESET_N='0') then
			count_reg <= (others=>'0');
			ready_reg <= '0';
			source_reg <= (others=>'0');
			below_reg <= (others=>'0');
			limit_reg <= (others=>'0');
			wave_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			count_reg <= count_next;
			ready_reg <= ready_next;
			source_reg <= source_next;
			below_reg <= below_next;
			limit_reg <= limit_next;
			wave_reg <= wave_next;
		end if;
	end process;

	-- the wave that the others work on
	process(OSC, WAVESELECT, SIDTYPE)
	begin
		source <= OSC;
		if (WAVESELECT(1)='1') then
			-- the 6581's top bit is pulled low in the oscillator itself
			source(11) <= OSC(11) and not(SIDTYPE);
		else
			source(0) <= '0';
			for i in 1 to 11 loop
				source(i) <= OSC(i-1) xor OSC(11);
			end loop;
		end if;
	end process;

	-- count the 0s: in threes, then add those up
	process(source)
		type threes_type is array(0 to 3) of unsigned(1 downto 0);
		variable threes : threes_type;
		variable z : std_logic_vector(2 downto 0);
	begin
		for i in 0 to 3 loop
			z := not(source(i*3+2 downto i*3));
			threes(i)(0) := z(0) xor z(1) xor z(2);
			threes(i)(1) := (z(0) and z(1)) or (z(0) and z(2)) or (z(1) and z(2));
		end loop;
		zeros <= resize(resize(threes(0),3) + resize(threes(1),3),4) + resize(resize(threes(2),3) + resize(threes(3),3),4);
	end process;

	-- sequence
	process(count_reg, ready_reg, REQUEST, source, source_reg)
	begin
		count_next <= count_reg;
		ready_next <= '0';
		source_next(11 downto 12-bits) <= (others=>'1');
		source_next(11-bits downto 0) <= source_reg(11 downto bits);

		if (count_reg=0) then
			source_next <= source;
			-- the request is still up in the clock of READY: it isn't a new one
			if (REQUEST='1' and ready_reg='0') then
				count_next <= to_unsigned(12/bits,4);
			end if;
		else
			count_next <= count_reg-1;
			if (count_reg=1) then
				ready_next <= '1';
			end if;
		end if;
	end process;

	below(0) <= below_reg;
	limits(0) <= limit_reg;

	steps : for i in 0 to bits-1 generate
		step : entity work.SID_wave_formula_step
		PORT MAP
		(
			SOURCE => source_reg(i+4 downto i),
			BELOW => below(i),
			LIMIT => limits(i),

			FADE => FADE,
			BELOW_NEAREST => BELOW_NEAREST,
			ABOVE_NEAREST => ABOVE_NEAREST,
			LIMIT_FALLS => LIMIT_FALLS,

			BELOW_NEXT => below(i+1),
			LIMIT_NEXT => limits(i+1),
			WAVE => wave_bits(i)
		);
	end generate steps;

	process(count_reg, below, limits, zeros, LIMIT, ABOVE_NEAREST)
		variable above : std_logic_vector(8 downto 0);     -- 16 for each 0
	begin
		below_next <= below(bits);
		limit_next <= limits(bits);

		if (count_reg=0) then
			below_next <= (others=>'0');
			above := (others=>'0');
			if (ABOVE_NEAREST='0') then
				above(7 downto 4) := std_logic_vector(zeros);
			end if;
			limit_next <= signed(resize(unsigned(LIMIT),9)) - signed(above);
		end if;
	end process;

	process(count_reg, wave_reg, wave_bits)
	begin
		wave_next <= wave_reg;
		if (count_reg/=0) then
			wave_next <= wave_bits & wave_reg(7 downto bits);
		end if;
	end process;

	-- output
	READY <= ready_reg;
	WAVE <= wave_reg;

END vhdl;
