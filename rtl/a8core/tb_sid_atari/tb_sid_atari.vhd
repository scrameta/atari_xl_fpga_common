-- GHDL testbench for PokeyMAX's SIDs in pokeymax_atari, with their filter tables from pokeymax_tables:
-- * pokeymax_tables: both SIDs read all of their tables at the same time, with the settings, ADPCM and PSG in
--   between. filter_tables.hex is the flash from pokeyv2/init.c, words $200 to $BFF
-- * pokeymax_atari: notes on each SID reach the outputs, and the filter works by its cutoff, for 8580 and 6581
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.textio.all;
use std.env.finish;

entity tb_sid_atari is
	generic (
		sid : natural := 0;                          -- which one plays
		sidtype : natural := 0                       -- 0=8580, 1=6581
	);
end entity;

architecture sim of tb_sid_atari is
	subtype byte is std_logic_vector(7 downto 0);
	constant settings : std_logic_vector(63 downto 0) := x"1F003F2204BC5031"; -- atari800core's default: 8580
	type image_type is array(16#200# to 16#BFF#) of std_logic_vector(31 downto 0);
	type rom_addr_type is array(1 downto 0) of std_logic_vector(16 downto 0);

	signal clk, reset_n : std_logic := '0';
	signal stop : boolean := false;
	signal enable : std_logic := '0';

	-- pokeymax_tables
	signal image : image_type;
	signal rom_request, rom_ready : std_logic_vector(1 downto 0) := "00";
	signal rom_addr : rom_addr_type := (others => (others => '0'));
	signal rom_data : std_logic_vector(31 downto 0);
	signal rom_done : std_logic_vector(1 downto 0) := "00";
	signal other_request, other_ready : std_logic := '0';

	-- pokeymax_atari
	signal request, ack : std_logic := '0';
	signal write_n : std_logic := '1';
	signal addr, di : byte := x"00";
	signal do : byte;
	signal audio_l, audio_r : std_logic_vector(15 downto 0);
	signal listen : boolean := false;
	signal low_l, high_l, low_r, high_r : integer := 0;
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

	process
		file f : text open read_mode is "a8core/tb_sid_atari/filter_tables.hex";
		variable l : line;
		variable w : std_logic_vector(31 downto 0);
	begin
		for i in image'range loop readline(f, l); hread(l, w); image(i) <= w; end loop;
		wait;
	end process;

	tables : entity work.pokeymax_tables
	generic map (enable_sid => 1)
	port map (CLK => clk, RESET_N => reset_n, SETTINGS => settings, CONFIG_REQUEST => '0', CONFIG_READY => open, CONFIG_ADDR => "0",
		ADPCM_STEP_REQUEST => other_request, ADPCM_STEP_READY => other_ready, ADPCM_STEP_ADDR => "0000001",
		PSG_PROFILE_REQUEST => '0', PSG_PROFILE_READY => open, PSG_PROFILE_ADDR => "0000000",
		SID_ROM_REQUEST => rom_request, SID_ROM_READY => rom_ready, SID_ROM_ADDR1 => rom_addr(0), SID_ROM_ADDR2 => rom_addr(1),
		DATA_OUT => rom_data);

	readers : for s in 0 to 1 generate
		process
			variable s1 : positive := 5 + s;
			variable s2 : positive := 9;
			variable r : real;
			variable n, a : natural;
		begin
			wait until rising_edge(clk) and reset_n = '1';
			for i in image'range loop
				a := i when s = 0 else image'high + image'low - i;
				next when a >= 16#220# and a < 16#400#;       -- not a table of the SID
				rom_addr(s) <= std_logic_vector(to_unsigned(a, 17));
				rom_request(s) <= '1';
				n := 0;
				loop
					wait until rising_edge(clk);
					exit when rom_ready(s) = '1';
					n := n + 1;
					assert n < 20 report "no answer" severity failure;
				end loop;
				assert rom_data = image(a) report "word " & to_hstring(to_unsigned(a, 12)) & " is " & to_hstring(rom_data) severity failure;
				rom_request(s) <= '0';
				uniform(s1, s2, r);
				for w in 1 to integer(floor(r * 4.0)) loop wait until rising_edge(clk); end loop;
			end loop;
			rom_done(s) <= '1';
			wait;
		end process;
	end generate;

	process
	begin
		wait until rising_edge(clk) and reset_n = '1';
		other_request <= '1';
		wait until rising_edge(clk) and other_ready = '1';
		assert rom_data = x"00000008" report "ADPCM step" severity failure;
		other_request <= '0';
		for w in 1 to 6 loop wait until rising_edge(clk); end loop;
	end process;

	dut : entity work.pokeymax_atari
	generic map (cycle_length => 32, pokeys => 1, enable_sid => 1)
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

	process(clk)
	begin
		if rising_edge(clk) then
			if listen then
				low_l <= minimum(low_l, to_integer(signed(audio_l))); high_l <= maximum(high_l, to_integer(signed(audio_l)));
				low_r <= minimum(low_r, to_integer(signed(audio_r))); high_r <= maximum(high_r, to_integer(signed(audio_r)));
			else
				low_l <= 32767; high_l <= -32768; low_r <= 32767; high_r <= -32768;
			end if;
		end if;
	end process;

	process
		type level_type is array(0 to 3) of integer;
		constant b : natural := 16#40# + 32 * sid;
		variable level : level_type;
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
		-- a wave on voice 1, through the low pass filter or not, and how loud it is at the outputs
		procedure note(wave : natural; cutoff : natural; filtered : natural; n : natural) is
		begin
			cpu(b + 21, '1', cutoff mod 8); cpu(b + 22, '1', cutoff / 8);
			cpu(b + 23, '1', filtered); cpu(b + 24, '1', 16#1F#);
			cpu(b + 4, '1', wave * 16 + 1);
			wait for 1 ms;
			listen <= true;
			wait for 0.6 ms;
			level(n) := maximum(high_l - low_l, high_r - low_r);
			listen <= false;
			wait for 1 us;
			report "SID " & integer'image(sid + 1) & " type " & integer'image(sidtype) & " wave " & integer'image(wave) &
				" cutoff " & integer'image(cutoff) & " filter " & integer'image(filtered) & ": " & integer'image(level(n));
		end procedure;
	begin
		for i in 1 to 10 loop wait until rising_edge(clk); end loop;
		reset_n <= '1';
		wait until rom_done = "11";
		report "the tables are the same as in the flash";

		cpu(16#0C#, '1', 16#3F#); cpu(16#11#, '0');
		assert v(2) = '1' report "no SID in the capabilities" severity failure;
		if sidtype = 1 then
			cpu(16#16#, '1', 16#11#); cpu(16#16#, '0');
			assert v = x"11" report "SID type reads " & to_hstring(v) severity failure;
		end if;
		cpu(16#0C#, '1', 0);

		cpu(b + 5, '1', 0); cpu(b + 6, '1', 16#F0#);
		cpu(b + 0, '1', 0); cpu(b + 1, '1', 16#80#);         -- 1.9kHz
		cpu(b + 2, '1', 0); cpu(b + 3, '1', 8);
		cpu(b + 4, '1', 16#21#);
		wait for 1.5 ms;                                     -- with the first note's, the attack
		note(2, 0, 0, 0);                                    -- sawtooth, not filtered
		note(2, 2047, 1, 1);                                 -- the filter open
		note(2, 60, 1, 2);                                   -- and nearly shut
		note(5, 0, 0, 3);                                    -- pulse and triangle, from the wave logic
		assert level(0) > 1000 report "no sound" severity failure;
		-- the 6581's F is at its lowest while the filter's state is negative (SID/f_distortion.vhdl), so one voice is quiet
		assert sidtype = 1 or level(1) > level(0) / 2 report "the open filter keeps the sound" severity failure;
		assert level(2) < level(1) / 2 report "the filter doesn't shut" severity failure;
		assert level(3) > 100 report "no combined wave" severity failure;

		report "PASSED";
		stop <= true;
		finish;
	end process;
end architecture;
