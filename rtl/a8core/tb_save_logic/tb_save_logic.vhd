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
use ieee.math_real.all;

-- save_logic=1 has to act like save_logic=0: reg_file (MLAB or registers) and pokeymax_tables (block RAM or logic),
-- side by side with the same random inputs.
ENTITY tb_save_logic IS
END tb_save_logic;

ARCHITECTURE sim OF tb_save_logic IS
	type data2 is array(0 to 1) of std_logic_vector(7 downto 0);
	type table2 is array(0 to 1) of std_logic_vector(31 downto 0);
	type ready2 is array(0 to 1) of std_logic_vector(3 downto 0);

	signal clk : std_logic := '0';
	signal reset_n : std_logic := '0';
	signal finished : boolean := false;

	signal addr : std_logic_vector(4 downto 0) := (others=>'0');
	signal data : std_logic_vector(7 downto 0) := (others=>'0');
	signal wr_en : std_logic := '0';
	signal do32 : data2;
	signal do16 : data2;

	-- 3:CPU 2:settings 1:ADPCM 0:PSG
	signal request : std_logic_vector(3 downto 0) := (others=>'0');
	signal table_addr : std_logic_vector(13 downto 0) := (others=>'0');
	signal ready : ready2;
	signal table_data : table2;
BEGIN
	clk <= not(clk) after 5 ns when not(finished);

	both : for i in 0 to 1 generate
		file32 : entity work.reg_file
		generic map (BYTES => 32, WIDTH => 5, SAVE_LOGIC => i)
		port map (CLK => clk, ADDR => addr, DATA_IN => data, WR_EN => wr_en, DATA_OUT => do32(i));

		file16 : entity work.reg_file
		generic map (BYTES => 16, WIDTH => 4, SAVE_LOGIC => i)
		port map (CLK => clk, ADDR => addr(3 downto 0), DATA_IN => data, WR_EN => wr_en, DATA_OUT => do16(i));

		tables : entity work.pokeymax_tables
		generic map (tables_in_ram => i)
		port map
		(
			CLK => clk, RESET_N => reset_n,
			SETTINGS => x"0123456789ABCDEF", CPU_SETTINGS => x"FEDCBA9876543210",
			CPU_REQUEST => request(3), CPU_READY => ready(i)(3), CPU_ADDR => "000000000000000" & table_addr(0), CPU_CFG => '0',
			CONFIG_REQUEST => request(2), CONFIG_READY => ready(i)(2), CONFIG_ADDR => table_addr(0 downto 0),
			ADPCM_STEP_REQUEST => request(1), ADPCM_STEP_READY => ready(i)(1), ADPCM_STEP_ADDR => table_addr(6 downto 0),
			PSG_PROFILE_REQUEST => request(0), PSG_PROFILE_READY => ready(i)(0), PSG_PROFILE_ADDR => table_addr(13 downto 7),
			SID_ROM_READY => open, AMY_ROM_READY => open,
			DATA_OUT => table_data(i)
		);
	end generate both;

	process
		variable s1 : positive := 1;
		variable s2 : positive := 2;
		variable r : real;
		variable answers : natural := 0;

		impure function rand(n : positive) return natural is
		begin
			uniform(s1,s2,r);
			return integer(floor(r*real(n)));
		end function rand;
	begin
		wait until falling_edge(clk);
		reset_n <= '1';

		-- fill the register files
		for i in 0 to 31 loop
			addr <= std_logic_vector(to_unsigned(i,5));
			data <= std_logic_vector(to_unsigned(rand(256),8));
			wr_en <= '1';
			wait until falling_edge(clk);
		end loop;

		for i in 1 to 100000 loop
			addr <= std_logic_vector(to_unsigned(rand(32),5));
			data <= std_logic_vector(to_unsigned(rand(256),8));
			wr_en <= '0';
			if (rand(4)=0) then
				wr_en <= '1';
			end if;

			-- requests stay up until they are ready, with their address
			if (request="0000") then
				table_addr <= std_logic_vector(to_unsigned(rand(16384),14));
				request <= std_logic_vector(to_unsigned(rand(16),4));
			else
				request <= request and not(ready(0));
			end if;

			wait until rising_edge(clk);
			assert do32(0)=do32(1) and do16(0)=do16(1) report "reg_file differs" severity failure;
			assert ready(0)=ready(1) report "ready differs" severity failure;
			if (ready(0)/="0000") then
				assert table_data(0)=table_data(1) and not(is_x(table_data(0))) report "tables differ" severity failure;
				answers := answers+1;
			end if;
			wait until falling_edge(clk);
		end loop;

		assert answers>10000 report "too few answers" severity failure;
		report "PASSED, " & integer'image(answers) & " answers from the tables";
		finished <= true;
		wait;
	end process;
END sim;
