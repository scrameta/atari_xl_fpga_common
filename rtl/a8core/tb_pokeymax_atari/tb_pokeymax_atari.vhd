-- GHDL testbench for PokeyMAX in the Atari core: address_decoder with pokeymax_atari, and an SDRAM of random
-- speed that ANTIC, the 6502, the DMA and the sample engine share.
-- A second sample engine with ideal RAM gets the same register accesses: each byte the 6502 reads from
-- sample RAM and each value that reaches a channel must be the same.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.env.finish;

entity tb_pokeymax_atari is
	generic (
		seed : positive := 1;
		fast_bits : natural := 0;               -- sample RAM in block RAM
		turbo : natural := 0;                   -- 1: the 6502 doesn't wait for its 1.79MHz cycle
		sdram_max : natural := 14;              -- clocks for an SDRAM access
		cycle_length : natural := 32
	);
end entity;

architecture sim of tb_pokeymax_atari is
	subtype byte is std_logic_vector(7 downto 0);
	-- not the defaults: saturate off, sio fifo setting off, divide $E4, gtia on all outputs, restrict $1F
	constant settings : std_logic_vector(63 downto 0) := x"1F001F22" & x"04BFE410";

	signal clk, reset_n : std_logic := '0';
	signal stop : boolean := false;
	signal enable : std_logic := '0';

	-- masters
	signal cpu_fetch, antic_fetch, dma_fetch : std_logic := '0';
	signal cpu_addr, antic_addr : std_logic_vector(15 downto 0) := (others => '0');
	signal cpu_write_n : std_logic := '1';
	signal cpu_write_data : byte := x"00";
	signal dma_addr : std_logic_vector(23 downto 0) := (others => '0');
	signal dma_read, dma_write32 : std_logic := '0';
	signal dma_write_data : std_logic_vector(31 downto 0) := (others => '0');
	signal ready_cpu, ready_antic, ready_dma : std_logic;
	signal memory_data, write_data : std_logic_vector(31 downto 0);
	signal noise, noise_cpu : boolean := false;   -- antic and dma, 6502 to RAM

	-- sdram
	type mem_type is array(natural range <>) of byte;
	shared variable mem : mem_type(0 to 16#7FFFFF#) := (others => x"00");
	signal sdram_addr : std_logic_vector(22 downto 0);
	signal sdram_request, sdram_write : std_logic;
	signal sdram_complete : std_logic := '0';
	signal sdram_do : std_logic_vector(31 downto 0) := (others => 'X');
	signal width_8, width_32 : std_logic;

	signal pokey_request, pokey_write_n, pokey_ack : std_logic;
	signal pokey_addr, pokey_do, cache_do : byte;
	signal sr_request, sr_urgent, sr_ready, sr_write : std_logic;
	signal sr_addr : std_logic_vector(15 downto 0);
	signal sr_data : byte;

	-- the ideal one
	signal ref_enable, ref_request, ref_write, ref_read, ref_step_back : std_logic;
	signal ref_addr, ref_di, ref_do : byte;
	signal ref_do_reg : byte := x"00";               -- as pokeymax_atari's register on its read data
	signal ref_ram_addr : std_logic_vector(15 downto 0);
	signal ref_ram_we : std_logic;
	signal ref_ram_wdata, ref_ram_data : byte := x"00";
	shared variable ref_mem : mem_type(0 to 65535) := (others => x"00");
	signal ref_step_addr : std_logic_vector(6 downto 0);
	signal ref_step_request, ref_step_ready : std_logic;
	signal ref_step_data : std_logic_vector(31 downto 0);

	-- what reached the channels
	type stores_type is array(0 to 3, 0 to 4095) of std_logic_vector(12 downto 0);
	shared variable dut_stores, ref_stores : stores_type;
	type counts_type is array(0 to 3) of natural;
	shared variable dut_count, ref_count : counts_type := (others => 0);
begin
	clk <= not clk after 5 ns when not stop else '0';

	process(clk)
		variable n : natural := 0;
	begin
		if rising_edge(clk) then
			n := (n + 1) mod cycle_length;
			enable <= '1' when n = 0 else '0';
		end if;
	end process;

	decoder : entity work.address_decoder
	generic map (covox => 1)
	port map (
		CLK => clk, reset_n => reset_n,
		CPU_ADDR => cpu_addr, CPU_FETCH => cpu_fetch, CPU_WRITE_N => cpu_write_n, CPU_WRITE_DATA => cpu_write_data,
		ANTIC_ADDR => antic_addr, ANTIC_FETCH => antic_fetch,
		DMA_ADDR => dma_addr, DMA_FETCH => dma_fetch, DMA_READ_ENABLE => dma_read, DMA_32BIT_WRITE_ENABLE => dma_write32,
		DMA_16BIT_WRITE_ENABLE => '0', DMA_8BIT_WRITE_ENABLE => '0', DMA_WRITE_DATA => dma_write_data,
		SAMPLE_RAM_REQUEST => sr_request, SAMPLE_RAM_URGENT => sr_urgent, SAMPLE_RAM_WRITE_ENABLE => sr_write,
		SAMPLE_RAM_ADDR => sr_addr, SAMPLE_RAM_WRITE_DATA => sr_data, SAMPLE_RAM_READY => sr_ready,
		ROM_DATA => x"00", GTIA_DATA => x"00", CACHE_GTIA_DATA => x"00", POKEY_DATA => pokey_do, CACHE_POKEY_DATA => cache_do,
		ANTIC_DATA => x"00", CACHE_ANTIC_DATA => x"00", PIA_DATA => x"00", RAM_DATA => x"0000", PBI_DATA => x"00",
		PBI_TAKEOVER => '0', RAM_REQUEST_COMPLETE => '1', ROM_REQUEST_COMPLETE => '1', PBI_REQUEST_COMPLETE => '1',
		POKEY_REQUEST_COMPLETE => pokey_ack, PORTB => x"FF", rom_in_ram => '1', cart_select => "000000", ram_select => "000",
		CART_RD5 => '0', PBI_MPD_N => '1',
		MEMORY_DATA => memory_data, MEMORY_READY_ANTIC => ready_antic, MEMORY_READY_DMA => ready_dma, MEMORY_READY_CPU => ready_cpu,
		POKEY_REQUEST => pokey_request, POKEY_ADDR => pokey_addr, POKEY_WRITE_N => pokey_write_n,
		WIDTH_8bit_ACCESS => width_8, WIDTH_32bit_ACCESS => width_32,
		SDRAM_ADDR => sdram_addr, SDRAM_WRITE_EN => sdram_write, SDRAM_REQUEST => sdram_request,
		SDRAM_REQUEST_COMPLETE => sdram_complete, SDRAM_DATA => sdram_do, WRITE_DATA => write_data,
		freezer_enable => '0', freezer_activate => '0');

	dut : entity work.pokeymax_atari
	generic map (cycle_length => cycle_length, pokeys => 2, enable_covox => 1, enable_psg => 1, enable_sample => 1,
		enable_copper => 1, sample_ram_fast_bits => fast_bits)
	port map (
		CLK => clk, RESET_N => reset_n, ENABLE_CYCLE => enable,
		REQUEST => pokey_request, ADDR => pokey_addr, WRITE_N => pokey_write_n, DATA_IN => write_data(7 downto 0),
		ACK => pokey_ack, DATA_OUT => pokey_do, CACHE_DATA_OUT => cache_do, IRQ_N => open,
		PAL => '1', SETTINGS => settings,
		SIO_RXD => '1', SIO_TXD => open, SIO_CLOCKIN_IN => '1', SIO_CLOCKIN_OUT => open, SIO_CLOCKIN_OE => open, SIO_CLOCKOUT => open,
		KEYBOARD_SCAN => open, KEYBOARD_RESPONSE => "11", POT_IN => x"00", POT_RESET => open,
		GTIA_SOUND => '0', SIO_AUDIO => x"00", AUDIO_L => open, AUDIO_R => open,
		SAMPLE_RAM_REQUEST => sr_request, SAMPLE_RAM_URGENT => sr_urgent, SAMPLE_RAM_READY => sr_ready, SAMPLE_RAM_ADDR => sr_addr,
		SAMPLE_RAM_WRITE_ENABLE => sr_write, SAMPLE_RAM_WRITE_DATA => sr_data, SAMPLE_RAM_READ_DATA => sdram_do(7 downto 0));

	-- SDRAM: the request is one clock, the address and data stay until complete
	process
		variable s1 : positive := seed; variable s2 : positive := 7;
		variable r : real;
		variable a : natural;
	begin
		wait until rising_edge(clk) and sdram_request = '1';
		uniform(s1, s2, r);
		for i in 2 to 4 + integer(floor(r * real(sdram_max - 3))) loop
			wait until rising_edge(clk);
			assert sdram_request = '0' report "SDRAM request during another" severity failure;
		end loop;
		a := to_integer(unsigned(sdram_addr));
		if sdram_write = '1' then
			assert width_8 = '1' or width_32 = '1' report "no width" severity failure;
			for i in 0 to 3 loop
				if i = 0 or width_32 = '1' then mem(a + i) := write_data(8*i+7 downto 8*i); end if;
			end loop;
		end if;
		sdram_do <= mem((a + 3) mod 16#800000#) & mem((a + 2) mod 16#800000#) & mem((a + 1) mod 16#800000#) & mem(a);
		sdram_complete <= '1';
		wait until rising_edge(clk);
		sdram_complete <= '0';
		sdram_do <= (others => 'X');
	end process;

	-- ANTIC, a fetch in some of the cycles, from a pattern at $2000
	process
		variable s1 : positive := seed + 100; variable s2 : positive := 7;
		variable r : real;
		variable a : natural;
	begin
		wait until rising_edge(clk) and enable = '1';
		uniform(s1, s2, r);
		if noise and r < 0.5 then
			a := 16#2000# + integer(floor(r * 8000.0));
			antic_addr <= std_logic_vector(to_unsigned(a, 16));
			antic_fetch <= '1';
			wait until rising_edge(clk) and ready_antic = '1';
			assert memory_data(7 downto 0) = mem(a) report "ANTIC's data at " & integer'image(a) severity failure;
			antic_fetch <= '0';
		end if;
	end process;

	-- DMA: 32 bits at a time, written and read back
	process
		variable s1 : positive := seed + 200; variable s2 : positive := 7;
		variable r : real;
		variable d : std_logic_vector(31 downto 0);
	begin
		wait until rising_edge(clk);
		if noise then
			uniform(s1, s2, r);
			for i in 1 to integer(floor(r * 100.0)) loop wait until rising_edge(clk); end loop;
			dma_addr <= x"C" & "000" & std_logic_vector(to_unsigned(integer(floor(r * 30000.0)), 15)) & "00";
			d := std_logic_vector(to_unsigned(integer(floor(r * 2.0e9)), 32));
			dma_write_data <= d;
			dma_fetch <= '1'; dma_write32 <= '1'; dma_read <= '0';
			wait until rising_edge(clk) and ready_dma = '1';
			dma_fetch <= '0'; dma_write32 <= '0';
			wait until rising_edge(clk);
			dma_fetch <= '1'; dma_read <= '1';
			wait until rising_edge(clk) and ready_dma = '1';
			assert memory_data = d report "DMA's data" severity failure;
			dma_fetch <= '0'; dma_read <= '0';
		end if;
	end process;

	-- the ideal sample engine, on PokeyMAX's register bus
	ref_enable <= << signal .tb_pokeymax_atari.dut.enable_double_cycle : std_logic >>;
	ref_request <= << signal .tb_pokeymax_atari.dut.core.REQUEST : std_logic >>;
	ref_write <= << signal .tb_pokeymax_atari.dut.core.SAMPLE_WRITE_ENABLE : std_logic >>;
	ref_read <= << signal .tb_pokeymax_atari.dut.core.SAMPLE_READ_ENABLE : std_logic >>;
	ref_step_back <= << signal .tb_pokeymax_atari.dut.core.SAMPLE_STEP_BACK : std_logic >>;
	ref_addr <= << signal .tb_pokeymax_atari.dut.core.ADDR_IN : std_logic_vector(7 downto 0) >>;
	ref_di <= << signal .tb_pokeymax_atari.dut.core.WRITE_DATA : std_logic_vector(7 downto 0) >>;

	ref : entity work.sample_top
	port map (CLK => clk, RESET_N => reset_n, ENABLE => ref_enable, REQUEST => ref_request, WRITE_ENABLE => ref_write,
		READ_ENABLE => ref_read, ADDR => ref_addr(4 downto 0), DI => ref_di, DO => ref_do, AUDIO0 => open, AUDIO1 => open, IRQ => open,
		AUDIO_IN0 => x"0000", AUDIO_IN1 => x"0000",
		RAM_ADDR => ref_ram_addr, RAM_WRITE_ENABLE => ref_ram_we, RAM_DATA => ref_ram_data, RAM_WRITE_DATA => ref_ram_wdata,
		RAM_STEP_BACK => ref_step_back,
		RAM_READ_STEPPED => open, INTBUS_REQUEST => open, INTBUS_ADDR => open, INTBUS_WRITE_ENABLE => open, INTBUS_WRITE_DATA => open,
		ADPCM_STEP_ADDR => ref_step_addr, ADPCM_STEP_REQUEST => ref_step_request, ADPCM_STEP_READY => ref_step_ready,
		ADPCM_STEP_VALUE => ref_step_data(14 downto 0));

	ref_tables : entity work.pokeymax_tables
	port map (CLK => clk, RESET_N => reset_n, SETTINGS => settings, CONFIG_REQUEST => '0', CONFIG_READY => open, CONFIG_ADDR => "0",
		ADPCM_STEP_REQUEST => ref_step_request, ADPCM_STEP_READY => ref_step_ready, ADPCM_STEP_ADDR => ref_step_addr,
		PSG_PROFILE_REQUEST => '0', PSG_PROFILE_READY => open, PSG_PROFILE_ADDR => "0000000", DATA_OUT => ref_step_data);

	process(clk)
	begin
		if rising_edge(clk) then
			ref_do_reg <= ref_do;
			ref_ram_data <= ref_mem(to_integer(unsigned(ref_ram_addr)));
			if ref_ram_we = '1' then ref_mem(to_integer(unsigned(ref_ram_addr))) := ref_ram_wdata; end if;
		end if;
	end process;

	process(clk)
		procedure note(variable s : inout stores_type; variable n : inout counts_type;
				st : std_logic; ch : std_logic_vector(1 downto 0); d : std_logic_vector(12 downto 0)) is
			variable c : natural range 0 to 3;
		begin
			if st = '1' then
				c := to_integer(unsigned(ch));
				if n(c) < 4096 then s(c, n(c)) := d; n(c) := n(c) + 1; end if;
			end if;
		end procedure;
	begin
		if rising_edge(clk) then
			note(dut_stores, dut_count,
				<< signal .tb_pokeymax_atari.dut.core.sample_on.sample1.store : std_logic >>,
				<< signal .tb_pokeymax_atari.dut.core.sample_on.sample1.store_channel : std_logic_vector(1 downto 0) >>,
				<< signal .tb_pokeymax_atari.dut.core.sample_on.sample1.store_data : std_logic_vector(12 downto 0) >>);
			note(ref_stores, ref_count,
				<< signal .tb_pokeymax_atari.ref.store : std_logic >>,
				<< signal .tb_pokeymax_atari.ref.store_channel : std_logic_vector(1 downto 0) >>,
				<< signal .tb_pokeymax_atari.ref.store_data : std_logic_vector(12 downto 0) >>);
		end if;
	end process;

	process
		variable s1 : positive := seed + 300; variable s2 : positive := 7;
		variable v : byte;
		variable a, n, sum : natural;
		variable fetches : natural;

		impure function rnd(n : positive) return natural is
			variable r : real;
		begin
			uniform(s1, s2, r);
			return integer(floor(r * real(n)));
		end function;
		-- one access of the 6502, on its own cycle unless turbo
		procedure cpu(ad : natural; write : boolean; d : natural := 0) is
		begin
			if turbo = 0 then
				wait until rising_edge(clk) and enable = '1';
			else
				for i in 1 to 1 + rnd(3) loop wait until rising_edge(clk); end loop;
			end if;
			cpu_addr <= std_logic_vector(to_unsigned(ad, 16));
			cpu_write_n <= '0' when write else '1';
			cpu_write_data <= std_logic_vector(to_unsigned(d, 8));
			cpu_fetch <= '1';
			fetches := 0;
			loop
				wait until rising_edge(clk);
				exit when ready_cpu = '1';
				fetches := fetches + 1;
				assert fetches < 1000 report "the 6502 hangs" severity failure;
			end loop;
			v := memory_data(7 downto 0);
			if not write and ad >= 16#D280# and ad < 16#D288# then
				assert v = ref_do_reg report "$" & to_hstring(to_unsigned(ad, 16)) & " reads " & to_hstring(v) & ", not " & to_hstring(ref_do_reg) severity failure;
			end if;
			cpu_fetch <= '0';
			cpu_write_n <= '1';
		end procedure;
		procedure sta(ad : natural; d : natural) is
		begin
			cpu(ad, true, d);
		end procedure;
		procedure check(ad : natural; d : natural) is
		begin
			cpu(ad, false);
			assert unsigned(v) = d report "$" & to_hstring(to_unsigned(ad, 16)) & " reads " & to_hstring(v) & ", not " & to_hstring(to_unsigned(d, 8)) severity failure;
		end procedure;
		procedure pointer(ad : natural) is
		begin
			sta(16#D284#, ad mod 256); sta(16#D285#, ad / 256);
		end procedure;
		procedure pokes(d : std_logic_vector) is
			variable b : std_logic_vector(0 to d'length - 1) := d;
		begin
			for i in 0 to d'length / 8 - 1 loop sta(16#D287#, to_integer(unsigned(b(8*i to 8*i+7)))); end loop;
		end procedure;
		-- channels as ch: address, length and period in the same way for all four
		procedure play(adpcm : natural; bits8 : natural; period : natural) is
		begin
			-- Stopping starts the period again: a long one. The channels count while they are off, and a count that
			-- ends just as a channel is turned on makes an extra fetch, which either engine may or may not get done.
			for ch in 0 to 3 loop
				sta(16#D288#, ch + 1); sta(16#D28D#, 16#FF#); sta(16#D28E#, 16#0F#);
			end loop;
			sta(16#D290#, 0);
			sta(16#D293#, bits8 * 16 + adpcm);
			for ch in 0 to 3 loop
				sta(16#D288#, ch + 1);
				sta(16#D289#, ch * 3); sta(16#D28A#, 16#40# + 16#30# * ch);
				sta(16#D28B#, 50 + ch); sta(16#D28C#, 0);
				sta(16#D28D#, period + ch); sta(16#D28E#, 0);
			end loop;
			dut_count := (others => 0); ref_count := (others => 0);
			sta(16#D290#, 15);
		end procedure;
		procedure compare(what : string; least : natural) is
		begin
			for ch in 0 to 3 loop
				n := minimum(dut_count(ch), ref_count(ch));
				assert n >= least and abs(dut_count(ch) - ref_count(ch)) <= 2
					report what & ": channel " & integer'image(ch) & " got " & integer'image(dut_count(ch)) & " of " & integer'image(ref_count(ch)) severity failure;
				for i in 0 to n - 1 loop
					assert dut_stores(ch, i) = ref_stores(ch, i) report what & ": channel " & integer'image(ch) & " value " & integer'image(i) severity failure;
				end loop;
			end loop;
			report what & ": " & integer'image(n) & " values the same";
		end procedure;
		procedure mixed(n : natural) is
		begin
			for i in 1 to n loop
				case rnd(8) is
					when 0 => sta(16#D284#, rnd(256));
					when 1 => sta(16#D286#, rnd(256));
					when 2 | 3 => sta(16#D287#, rnd(256));
					when 4 => cpu(16#D286#, false);
					when 5 => cpu(16#D287#, false);
					when 6 => a := 16#2000# + rnd(8000); check(a, to_integer(unsigned(mem(a))));
					when others => a := 16#1000# + rnd(4000); sta(a, i mod 256); check(a, i mod 256);
				end case;
			end loop;
		end procedure;
	begin
		for i in 16#2000# to 16#3FFF# loop mem(i) := std_logic_vector(to_unsigned((i * 7 + i / 256) mod 256, 8)); end loop;
		for i in 1 to 10 loop wait until rising_edge(clk); end loop;
		reset_n <= '1';
		noise <= true;
		for i in 1 to 50 loop wait until rising_edge(clk); end loop;

		-- the settings from the port, with the machine's PAL
		check(16#D20C#, 1);
		sta(16#D200#, 16#55#); sta(16#D210#, 16#66#);
		sta(16#D20C#, 16#3F#);
		check(16#D210#, 16#30#); check(16#D212#, 16#E4#); check(16#D213#, 16#8F#); check(16#D217#, 16#5F#);
		check(16#D211#, 2#00111001#);                    -- two POKEYs, PSG, covox and samples
		sta(16#D212#, 16#50#); check(16#D212#, 16#50#);  -- and they can be changed
		sta(16#D20C#, 0);
		-- the freezer's copy of POKEY's registers: the config window's writes aren't in it
		wait until rising_edge(clk); cpu(16#D200#, false);
		assert memory_data(15 downto 8) = x"55" report "POKEY 1's mirror" severity failure;
		cpu(16#D210#, false);
		assert memory_data(15 downto 8) = x"66" report "POKEY 2's mirror" severity failure;
		cpu(16#D212#, false);
		assert memory_data(15 downto 8) /= x"50" report "the mirror has a setting" severity failure;

		-- covox, also at $D6xx. They read back signed
		sta(16#D601#, 16#77#); check(16#D281#, 16#F7#); sta(16#D280#, 16#88#); check(16#D280#, 16#08#);

		-- the 6502 and sample RAM
		pointer(0);
		for i in 0 to 2047 loop sta(16#D287#, 0); end loop; -- the block RAM, and the copper's area in it
		pointer(16#07F0#);
		mixed(1200);
		pointer(0);
		for i in 0 to 511 loop cpu(16#D287#, false); end loop;

		-- samples, with the 6502 busy
		for ch in 0 to 3 loop
			pointer(16#4000# + 16#3000# * ch);
			for i in 0 to 60 loop sta(16#D287#, rnd(256)); end loop;
		end loop;
		pointer(16#07F0#);
		play(adpcm => 0, bits8 => 15, period => 24); mixed(1300); compare("8 bits", 60);
		play(adpcm => 0, bits8 => 0, period => 24); mixed(1300); compare("4 bits", 60);
		play(adpcm => 15, bits8 => 0, period => 30); mixed(1300); compare("ADPCM", 60);
		play(adpcm => 5, bits8 => 10, period => 40); mixed(1300); compare("ADPCM and 8 bits", 40);

		-- the copper, with samples on channels 1 and 4: add up the 40 bytes at $3000 and store the covox register to $3100, 40 times
		pointer(16#3000#);
		sum := 0;
		for i in 1 to 40 loop n := rnd(256); sum := (sum + n) mod 256; sta(16#D287#, n); end loop;
		pointer(16#1000#);
		pokes(x"C000" & x"C90E" & x"C030" & x"C90F" & x"C028" & x"C900" & x"C000" & x"C901" & -- R15:R14=$3000, R0=40, R1=0
			x"D5" & x"C301" & x"C901" & x"F8101000" &                                          -- $1010: LDA (R14)+, ADD R1, STA R1, DJNZ
			x"C802" &                                                                          -- MOVA 2
			x"C000" & x"C90E" & x"C031" & x"C90F" & x"C028" & x"C900" &
			x"CA01" & x"F8271000" &                                                            -- $1027: STORE 1, DJNZ
			x"D3");
		sta(16#D290#, 9);
		sta(16#D281#, 16#77#);
		sta(16#D295#, 1);                                -- run
		sta(16#D296#, 0); sta(16#D297#, 16#10#); sta(16#D29D#, 16#80#); sta(16#D298#, 0);
		pointer(16#5000#);
		n := 0;
		loop
			cpu(16#D286#, false); sta(16#D287#, rnd(256));
			cpu(16#D298#, false);
			exit when v(0) = '0';
			n := n + 1;
			assert n < 1500 report "the copper doesn't stop" severity failure;
		end loop;
		report "copper: " & integer'image(3 * n) & " accesses";
		cpu(16#D299#, false);
		assert v = x"00" report "copper error" severity failure;
		sta(16#D290#, 0);
		cpu_addr <= x"D282"; wait until rising_edge(clk) and enable = '1';
		cpu_fetch <= '1'; wait until rising_edge(clk) and ready_cpu = '1'; cpu_fetch <= '0';
		assert unsigned(memory_data(7 downto 0)) = (sum + 128) mod 256 report "the copper's sum" severity failure;
		-- (the ideal engine has no copper: look at the SDRAM)
		for i in 0 to 39 loop
			assert mem(16#783100# + i) = x"F7" report "the copper's STORE " & integer'image(i) severity failure;
		end loop;

		report "PASSED";
		stop <= true;
		finish;
	end process;
end architecture;
