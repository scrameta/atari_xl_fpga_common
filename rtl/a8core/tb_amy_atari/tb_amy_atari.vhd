-- GHDL testbench for AMY in pokeymax_atari: that it starts from amy1_image, takes commands from the 6502 bus and
-- reaches the outputs. A second amy1_top gets the same register writes, and its image from amy1_mem.hex (the same
-- as pokeyv2/amy1_mem.bin) at the same time as the first: both must give the same sound in every clock.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.finish;

entity tb_amy_atari is
	generic (
		play_ms : positive := 6                      -- to play
	);
end entity;

architecture sim of tb_amy_atari is
	subtype byte is std_logic_vector(7 downto 0);
	constant settings : std_logic_vector(63 downto 0) := x"1F003F2204BC5031"; -- atari800core's default

	signal clk, reset_n : std_logic := '0';
	signal stop : boolean := false;
	signal enable : std_logic := '0';

	signal request, ack : std_logic := '0';
	signal write_n : std_logic := '1';
	signal addr, di : byte := x"00";
	signal do : byte;
	signal audio_l, audio_r : std_logic_vector(15 downto 0);

	signal ref_reset_n : std_logic;
	signal ref_write, ref_ready : std_logic;
	signal ref_addr, ref_di : byte;
	signal ref_rom_addr : std_logic_vector(16 downto 0);
	signal ref_rom_data : std_logic_vector(31 downto 0) := (others => '0');
	signal ref_l, ref_r, dut_l, dut_r : signed(15 downto 0);

	signal playing : boolean := false;
	signal peak, out_peak, crossings : natural := 0;
begin
	clk <= not clk after 8.72 ns when not stop else '0';  -- 57.34MHz

	process(clk)
		variable n : natural := 0;
	begin
		if rising_edge(clk) then
			n := (n + 1) mod 32;
			enable <= '1' when n = 0 else '0';
		end if;
	end process;

	dut : entity work.pokeymax_atari
	generic map (cycle_length => 32, pokeys => 1, enable_amy => 1)
	port map (
		CLK => clk, RESET_N => reset_n, ENABLE_CYCLE => enable,
		REQUEST => request, ADDR => addr, WRITE_N => write_n, DATA_IN => di,
		ACK => ack, DATA_OUT => do, CACHE_DATA_OUT => open, IRQ_N => open,
		PAL => '1', SETTINGS => settings,
		SIO_RXD => '1', SIO_TXD => open, SIO_CLOCKIN_IN => '1', SIO_CLOCKIN_OUT => open, SIO_CLOCKIN_OE => open, SIO_CLOCKOUT => open,
		KEYBOARD_SCAN => open, KEYBOARD_RESPONSE => "11", POT_IN => x"00", POT_RESET => open,
		GTIA_SOUND => '0', SIO_AUDIO => x"00", AUDIO_L => audio_l, AUDIO_R => audio_r,
		SAMPLE_RAM_REQUEST => open, SAMPLE_RAM_URGENT => open, SAMPLE_RAM_READY => '0', SAMPLE_RAM_ADDR => open,
		SAMPLE_RAM_WRITE_ENABLE => open, SAMPLE_RAM_WRITE_DATA => open, SAMPLE_RAM_READ_DATA => x"00");

	ref_ready <= << signal .tb_amy_atari.dut.amy_rom_ready : std_logic >>;
	ref_write <= << signal .tb_amy_atari.dut.core.AMY_WRITE_ENABLE : std_logic >>;
	ref_addr <= << signal .tb_amy_atari.dut.core.ADDR_IN : std_logic_vector(7 downto 0) >>;
	ref_di <= << signal .tb_amy_atari.dut.core.WRITE_DATA : std_logic_vector(7 downto 0) >>;
	dut_l <= << signal .tb_amy_atari.dut.core.amy_on.amy1.AUDIO_L : signed(15 downto 0) >>;
	dut_r <= << signal .tb_amy_atari.dut.core.amy_on.amy1.AUDIO_R : signed(15 downto 0) >>;

	ref : entity work.amy1_top
	port map (CLK => clk, RESET_N => reset_n, WRITE_ENABLE => ref_write, ADDR => ref_addr(3 downto 0), DI => ref_di,
		DO => open, FIFO_FULL => open, ROM_ADDR => ref_rom_addr, ROM_DATA => ref_rom_data, ROM_REQUEST => open, ROM_READY => ref_ready,
		AUDIO_L => ref_l, AUDIO_R => ref_r, SAMPLE_STROBE => open, READY => open,
		DBG_STEP_EN => open, DBG_SAMP => open, DBG_OUTSTBN => open, DBG_V0 => open);

	process
		file f : text open read_mode is "a8core/tb_amy_atari/amy1_mem.hex";
		type image_type is array(0 to 1207) of std_logic_vector(31 downto 0);
		variable image : image_type;
		variable l : line;
		variable a : natural;
	begin
		for i in image'range loop readline(f, l); hread(l, image(i)); end loop;
		loop
			wait on ref_rom_addr;
			a := to_integer(unsigned(ref_rom_addr));
			if a < 1208 then ref_rom_data <= image(a); end if;
		end loop;
	end process;

	process(clk)
		variable words : natural := 0;
		variable last : std_logic := '0';
		variable o : integer;
	begin
		if rising_edge(clk) and reset_n = '1' then
			if ref_ready = '1' then
				-- word by word, but for OCTSPL, which nothing reads
				if words < 1152 or words >= 1184 then
					assert ref_rom_data = << signal .tb_amy_atari.dut.table_data : std_logic_vector(31 downto 0) >>
						report "image word " & integer'image(words) severity failure;
				end if;
				words := words + 1;
			end if;
			assert dut_l = ref_l and dut_r = ref_r report "the sound differs" severity failure;
			if playing then
				peak <= maximum(peak, abs(to_integer(dut_l)));
				out_peak <= maximum(out_peak, abs(to_integer(signed(audio_l))));
				if dut_l(15) /= last then crossings <= crossings + 1; end if;
				last := dut_l(15);
			end if;
		end if;
	end process;

	process
		variable v : byte;
		procedure cpu(a : natural; w : std_logic; d : natural := 0) is
		begin
			wait until rising_edge(clk) and enable = '1';
			addr <= std_logic_vector(to_unsigned(a, 8)); write_n <= not w; di <= std_logic_vector(to_unsigned(d, 8));
			request <= '1';
			wait until rising_edge(clk);
			request <= '0';
			while ack = '0' loop wait until rising_edge(clk); end loop;
			v := do;
		end procedure;
		-- a register of AMY, once it isn't busy
		procedure amy(r : natural; d : natural) is
			variable n : natural := 0;
		begin
			loop
				cpu(16#C0#, '0');
				exit when v(7) = '0';
				n := n + 1;
				assert n < 1000 report "AMY stays busy" severity failure;
			end loop;
			cpu(16#C0# + r, '1', d);
		end procedure;
	begin
		for i in 1 to 10 loop wait until rising_edge(clk); end loop;
		reset_n <= '1';
		for i in 1 to 20 loop wait until rising_edge(clk); end loop;

		-- the start of the "quick clear" test in pokeyv2/AMY: clear everything, then one harmonic up
		amy(0, 32); amy(1, 0);
		for i in 16 to 23 loop amy(0, i); end loop;
		amy(3, 0);
		for i in 64 to 127 loop amy(0, i); end loop;
		amy(0, 129);
		for i in 65 to 95 loop amy(0, 2 * i); end loop;
		amy(3, 240); amy(0, 64); amy(0, 65);
		amy(2, 23); amy(3, 76); amy(0, 8);
		amy(2, 26); amy(0, 9);
		amy(0, 49);
		playing <= true;
		wait for play_ms * 1 ms;
		report "peak " & integer'image(peak) & ", at the output " & integer'image(out_peak) & ", sign changes " & integer'image(crossings);
		assert peak > 1000 and out_peak > 100 and crossings > 2 report "no sound" severity failure;

		report "PASSED";
		stop <= true;
		finish;
	end process;
end architecture;
