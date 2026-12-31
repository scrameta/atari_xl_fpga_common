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

	-- clocks in state_setup. There are 8 between the commands, more than any of them needs
	constant setup_precharge : std_logic_vector(6 downto 0) := "0000000";
	constant setup_refresh1 : std_logic_vector(6 downto 0) := "0001000";
	constant setup_refresh2 : std_logic_vector(6 downto 0) := "0010000";
	constant setup_refresh3 : std_logic_vector(6 downto 0) := "0011000";
	constant setup_refresh4 : std_logic_vector(6 downto 0) := "0100000";
	constant setup_refresh5 : std_logic_vector(6 downto 0) := "0101000";
	constant setup_refresh6 : std_logic_vector(6 downto 0) := "0110000";
	constant setup_refresh7 : std_logic_vector(6 downto 0) := "0111000";
	constant setup_refresh8 : std_logic_vector(6 downto 0) := "1000000";
	constant setup_mode : std_logic_vector(6 downto 0) := "1010000";
	constant setup_end : std_logic_vector(6 downto 0) := "1010010";
	constant mode : std_logic_vector(12 downto 0) := "0000000110001"; -- cas latency 3, sequential, burst of 2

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
			when setup_precharge =>
				COMMAND.command <= sdram_command_precharge;
				COMMAND.addr(10) <= '1'; -- all banks
			when setup_refresh1|setup_refresh2|setup_refresh3|setup_refresh4|
				setup_refresh5|setup_refresh6|setup_refresh7|setup_refresh8 =>
				COMMAND.command <= sdram_command_refresh;
			when setup_mode =>
				COMMAND.command <= sdram_command_mode;
				COMMAND.addr <= mode;
			when setup_end =>
				state_next <= state_done;
			when others =>
			end case;
		when others =>
			delay_next <= delay_reg;
		end case;
	end process;

	-- output
	BUSY <= not(state_reg(1)); -- state_done. Straight from a register, as boards use this for their reset
END vhdl;
