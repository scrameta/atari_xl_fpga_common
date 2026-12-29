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

-- Initialises the SDRAM: wait, precharge all, 8 refreshes, mode.
ENTITY sdram_init IS
GENERIC
(
	powerup_clocks : natural := 11600   -- up to 65535
);
PORT
(
	CLK : IN STD_LOGIC;
	RESET_N : IN STD_LOGIC;

	BUSY : OUT STD_LOGIC;
	COMMAND : OUT sdram_command_t
);
END sdram_init;

ARCHITECTURE vhdl OF sdram_init IS
	constant state_powerup : std_logic_vector(1 downto 0) := "00";
	constant state_setup : std_logic_vector(1 downto 0) := "01";
	constant state_done : std_logic_vector(1 downto 0) := "10";
	signal state_reg, state_next : std_logic_vector(1 downto 0);
	signal delay_reg, delay_next : std_logic_vector(15 downto 0);
BEGIN
	-- register
	process(CLK,RESET_N)
	begin
		if (RESET_N='0') then
			state_reg <= state_powerup;
			delay_reg <= (others=>'0');
		elsif (CLK'event and CLK='1') then
			state_reg <= state_next;
			delay_reg <= delay_next;
		end if;
	end process;

	-- next state
	process(state_reg,delay_reg)
	begin
		state_next <= state_reg;
		delay_next <= std_logic_vector(unsigned(delay_reg)+1);
		COMMAND <= sdram_command_none;

		case state_reg is
		when state_powerup =>
			if (unsigned(delay_reg)=powerup_clocks-1) then
				state_next <= state_setup;
				delay_next <= (others=>'0');
			end if;
		when state_setup =>
			case delay_reg(6 downto 0) is
			when "0000000" =>
				COMMAND.command <= sdram_command_precharge;
				COMMAND.addr(10) <= '1'; -- all banks
			when "0001000"|"0010000"|"0011000"|"0100000"|"0101000"|"0110000"|"0111000"|"1000000" =>
				COMMAND.command <= sdram_command_refresh;
			when "1010000" =>
				COMMAND.command <= sdram_command_mode;
				COMMAND.addr <= "0000000110001"; -- cas latency 3, sequential, burst of 2
			when "1010010" => -- tMRD
				state_next <= state_done;
			when others =>
			end case;
		when others =>
			delay_next <= delay_reg;
		end case;
	end process;

	-- output
	BUSY <= '0' when state_reg=state_done else '1';
END vhdl;
