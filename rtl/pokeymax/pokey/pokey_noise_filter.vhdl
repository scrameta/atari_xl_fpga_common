---------------------------------------------------------------------------
-- (c) 2013 mark watson
-- I am happy for anyone to use this for non-commercial use.
-- If my vhdl files are used commercially or otherwise sold,
-- please contact me for explicit permission at scrameta (gmail).
-- This applies for source and binary form and derived works.
---------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.all;
use ieee.numeric_std.all;
	
ENTITY pokey_noise_filter IS
PORT 
( 
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;
	ENABLE_179 : IN STD_LOGIC;

	NOISE_SELECT : IN STD_LOGIC_VECTOR(2 downto 0);
		
	PULSE_IN : IN STD_LOGIC;

	NOISE_4 : IN STD_LOGIC;
	NOISE_5 : IN STD_LOGIC;
	NOISE_LARGE : IN STD_LOGIC;

	SYNC_RESET : IN STD_LOGIC;
	
	PULSE_OUT : OUT STD_LOGIC
);
END pokey_noise_filter;

-- The poly5 gate does not use the current poly5 bit: a latch takes that bit at each
-- timer pulse, and the pulse is gated with the bit latched at the pulse before. AUDC
-- bit 7 holds the latch at "pass" (die: sheet 4, the Cell 2 with Ld = timer, R = AUDC7).
-- The gate is half a cycle ahead of the rest, so there AUDC bit 7 counts a cycle earlier.
-- The output changes one cycle after that, which the high-pass filter depends on.
ARCHITECTURE vhdl OF pokey_noise_filter IS
	signal poly5_next : std_logic;
	signal poly5_reg : std_logic;
	signal poly5_off_next : std_logic;
	signal poly5_off_reg : std_logic;
	signal audclk : std_logic;
	signal out_next : std_logic;
	signal out_reg : std_logic;
	signal pulse_out_next : std_logic;
	signal pulse_out_reg : std_logic;
BEGIN
	process(clk,reset_n)
	begin
		if (reset_n='0') then
			poly5_reg <= '1';
			poly5_off_reg <= '0';
			out_reg <= '0';
			pulse_out_reg <= '0';
		elsif (clk'event and clk='1') then
			poly5_reg <= poly5_next;
			poly5_off_reg <= poly5_off_next;
			out_reg <= out_next;
			pulse_out_reg <= pulse_out_next;
		end if;
	end process;

	pulse_out <= pulse_out_reg;

	audclk <= pulse_in and (poly5_reg or poly5_off_reg);

	process(enable_179, pulse_in, noise_4, noise_5, noise_large, noise_select, poly5_reg, poly5_off_reg, audclk, out_reg, pulse_out_reg, sync_reset)
	begin
		poly5_next <= poly5_reg;
		poly5_off_next <= poly5_off_reg;
		out_next <= out_reg;
		pulse_out_next <= pulse_out_reg;

		if (pulse_in = '1') then
			poly5_next <= noise_5;
		end if;
		if (noise_select(2) = '1') then
			poly5_next <= '1';
		end if;

		if (enable_179 = '1') then
			poly5_off_next <= noise_select(2);
			pulse_out_next <= out_reg;
		end if;

		if (audclk = '1') then
			if (noise_select(0) = '1') then
				-- toggle
				out_next <= not(out_reg);
			else
				-- sample
				if (noise_select(1) = '1') then
					out_next <= noise_4;
				else
					out_next <= noise_large;
				end if;
			end if;
		end if;

		if (sync_reset = '1') then
			-- STIMER sets the channel output flip-flop (1 after the output
			-- inversion), so with high-pass off ch1/2 go silent and ch3/4 go on
			-- (AHRM STIMER register description; die: rstAudPhase forces the output node to 1).
			out_next <= '1';
		end if;
	end process;
end vhdl;
