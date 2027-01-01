-- GHDL testbench for PokeyMAX in the Atari core: address_decoder with pokeymax_atari, and an SDRAM of random
-- speed that ANTIC, the 6502, the DMA and the sample engine share.
-- A second sample engine with ideal RAM gets the same register accesses: each byte the 6502 reads from
-- sample RAM and each value that reaches a channel must be the same.
-- With own_port=1 the sample RAM is on its own port and bank of sdram_multiport instead, as with
-- sample_ram_port=1 of atari800core. All the others go through sdram_cache to port 0, and there is a real SDRAM model.
-- With mode or fifo not the default only what the user's switches change is checked.
-- With store=1 it is pokeycfg's Store, and what the board's firmware does with the settings.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.env.finish;
use work.sdram_pkg.all;
use work.PokeymaxVersion.all;

entity tb_pokeymax_atari is
	generic (
		seed : positive := 1;
		fast_bits : natural := 0;               -- sample RAM in block RAM
		turbo : natural := 0;                   -- 1: the 6502 doesn't wait for its 1.79MHz cycle
		own_port : natural := 0;
		calm : natural := 0;                    -- 1: no ANTIC and DMA. Then the 6502 may never be late with own_port=1
		sdram_max : natural := 14;              -- clocks for an SDRAM access
		cycle_length : natural := 32;
		mode : natural := 0;                    -- POKEYMAX_MODE: 1=two POKEYs, 2=one
		fifo : natural := 1;                    -- SIO_FIFO_SWITCH
		save_logic : natural := 0;              -- 1: mirrors in MLABs, tables in block RAM
		store : natural := 0                    -- 1: with pokeymax_settings_store, and only that is checked
	);
end entity;

architecture sim of tb_pokeymax_atari is
	subtype byte is std_logic_vector(7 downto 0);
	-- not the defaults: saturate off, sio fifo setting off, divide $E4, gtia on all outputs, restrict $1F
	constant settings : std_logic_vector(63 downto 0) := x"1F001F22" & x"04BFE410";
	constant version : string(1 to 8) := POKEYMAX_VERSION & "TBENCH";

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
	signal memory_data, memory_cache_data, atari_wdata : byte;
	signal dma_data, write_data : std_logic_vector(31 downto 0);
	signal dma_window : std_logic_vector(30 downto 0);
	signal a_dma_fetch, a_dma_write, a_dma_ready, a_request, a_write, a_complete : std_logic;
	signal a_dma_addr : std_logic_vector(15 downto 0);
	signal a_dma_wdata : byte;
	signal a_addr : std_logic_vector(22 downto 0);
	signal noise, noise_cpu : boolean := false;   -- antic and dma, 6502 to RAM

	-- sdram
	type mem_type is array(natural range <>) of byte;
	shared variable mem : mem_type(0 to 16#7FFFFF#) := (others => x"00");
	signal sdram_addr : std_logic_vector(22 downto 0);
	signal sdram_request, sdram_write : std_logic;
	signal sdram_complete : std_logic := '0';
	signal sdram_do : std_logic_vector(31 downto 0) := (others => 'X');
	signal width_8, width_16, width_32 : std_logic;

	signal mode_s : std_logic_vector(1 downto 0);
	signal mode_now : natural := mode;
	signal power_n : std_logic := '0';
	signal settings_in, stored, host_data : std_logic_vector(63 downto 0) := (others => '0');
	signal host_write : std_logic_vector(3 downto 0) := "0000";
	signal atari_write : std_logic_vector(1 downto 0);
	signal atari_write_data : std_logic_vector(31 downto 0);
	signal fifo_s, covox_s : std_logic;
	signal audio_l, audio_r : std_logic_vector(15 downto 0);
	signal sio_rxd : std_logic := '1';
	signal pokey_request, pokey_write_n, pokey_ack : std_logic;
	signal pokey_addr, pokey_do, cache_do : byte;
	signal sr_request, sr_urgent, sr_ready, sr_write : std_logic;
	signal sr_addr : std_logic_vector(15 downto 0);
	signal sr_data, sr_read_data : byte;
	signal sr_mmu_request, sr_mmu_ready : std_logic := '0';
	signal sdram_ready : std_logic := '0';
	-- the slowest access, in clocks. At normal speed it must be complete before the next, cycle_length later
	shared variable slow_cpu, late_cpu, slow_antic : natural := 0;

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
	random_clock : if own_port = 0 generate
		clk <= not clk after 5 ns when not stop else '0';
		sr_mmu_request <= sr_request;
		sr_ready <= sr_mmu_ready;
		sr_read_data <= sdram_do(7 downto 0);
		sdram_ready <= '1';
	end generate;

	process(clk)
		variable n : natural := 0;
	begin
		if rising_edge(clk) then
			n := (n + 1) mod cycle_length;
			enable <= '1' when n = 0 else '0';
		end if;
	end process;

	mode_s <= std_logic_vector(to_unsigned(mode_now, 2));
	fifo_s <= '1' when fifo = 1 else '0';
	covox_s <= '1' when mode = 0 else '0';           -- as in atari800core

	settings_in <= stored when store = 1 else settings;

	settings_store : entity work.pokeymax_settings_store
	port map (CLK => clk, RESET_N => power_n, ATARI_WRITE => atari_write, ATARI_WRITE_DATA => atari_write_data,
		HOST_WRITE => host_write, HOST_WRITE_DATA => host_data, SETTINGS => stored);

	decoder : entity work.address_decoder
	port map (
		CLK => clk, reset_n => reset_n,
		CPU_ADDR => cpu_addr, CPU_FETCH => cpu_fetch, CPU_WRITE_N => cpu_write_n, CPU_WRITE_DATA => cpu_write_data,
		ANTIC_ADDR => antic_addr, ANTIC_FETCH => antic_fetch,
		DMA_ADDR => a_dma_addr, DMA_FETCH => a_dma_fetch, DMA_WRITE_ENABLE => a_dma_write, DMA_WRITE_DATA => a_dma_wdata,
		SAMPLE_RAM_REQUEST => sr_mmu_request, SAMPLE_RAM_URGENT => sr_urgent, SAMPLE_RAM_WRITE_ENABLE => sr_write,
		SAMPLE_RAM_ADDR => sr_addr, SAMPLE_RAM_WRITE_DATA => sr_data, SAMPLE_RAM_READY => sr_mmu_ready,
		ROM_DATA => x"00", GTIA_DATA => x"00", CACHE_GTIA_DATA => x"00", POKEY_DATA => pokey_do, CACHE_POKEY_DATA => cache_do,
		ANTIC_DATA => x"00", CACHE_ANTIC_DATA => x"00", PIA_DATA => x"00", RAM_DATA => x"00", PBI_DATA => x"00",
		PBI_TAKEOVER => '0', RAM_REQUEST_COMPLETE => '1', ROM_REQUEST_COMPLETE => '1', PBI_REQUEST_COMPLETE => '1',
		POKEY_REQUEST_COMPLETE => pokey_ack, COVOX_SWITCH => covox_s, PORTB => x"FF", rom_in_ram => '1', cart_select => "000000", ram_select => "000",
		CART_RD5 => '0', PBI_MPD_N => '1',
		MEMORY_DATA => memory_data, MEMORY_CACHE_DATA => memory_cache_data, MEMORY_READY_ANTIC => ready_antic, MEMORY_READY_DMA => a_dma_ready, MEMORY_READY_CPU => ready_cpu,
		POKEY_REQUEST => pokey_request, POKEY_ADDR => pokey_addr, POKEY_WRITE_N => pokey_write_n,
		SDRAM_ADDR => a_addr, SDRAM_WRITE_EN => a_write, SDRAM_REQUEST => a_request,
		SDRAM_REQUEST_COMPLETE => a_complete, SDRAM_DATA => sdram_do(7 downto 0), WRITE_DATA => atari_wdata,
		freezer_enable => '0', freezer_activate => '0');

	dma_window <= work.firmware_address_pkg.zpu_address(dma_addr);
	masters : entity work.memory_masters
	port map (
		CLK => clk, RESET_N => reset_n, DMA_FETCH => dma_fetch, DMA_ADDR => dma_window, DMA_READ_ENABLE => dma_read,
		DMA_32BIT_WRITE_ENABLE => dma_write32, DMA_16BIT_WRITE_ENABLE => '0', DMA_8BIT_WRITE_ENABLE => '0', DMA_WRITE_DATA => dma_write_data,
		MEMORY_READY_DMA => ready_dma, DMA_MEMORY_DATA => dma_data,
		ATARI_WRITE_DATA => atari_wdata, ATARI_SDRAM_REQUEST => a_request, ATARI_SDRAM_WRITE_ENABLE => a_write, ATARI_SDRAM_ADDR => a_addr,
		ATARI_SDRAM_COMPLETE => a_complete, ATARI_RAM_REQUEST => '0', ATARI_RAM_WRITE_ENABLE => '0', ATARI_RAM_ADDR => (others => '0'),
		ATARI_ROM_REQUEST => '0', ATARI_ROM_WRITE_ENABLE => '0', ATARI_ROM_ADDR => (others => '0'),
		ATARI_DMA_FETCH => a_dma_fetch, ATARI_DMA_ADDR => a_dma_addr, ATARI_DMA_WRITE_ENABLE => a_dma_write, ATARI_DMA_WRITE_DATA => a_dma_wdata,
		ATARI_DMA_READY => a_dma_ready, ATARI_DATA => memory_data, ATARI_CACHE_DATA => memory_cache_data,
		SDRAM_REQUEST => sdram_request, SDRAM_REQUEST_COMPLETE => sdram_complete, SDRAM_WRITE_ENABLE => sdram_write, SDRAM_ADDR => sdram_addr,
		SDRAM_WRITE_DATA => write_data, SDRAM_WIDTH(0) => width_8, SDRAM_WIDTH(1) => width_16, SDRAM_WIDTH(2) => width_32, SDRAM_DATA => sdram_do,
		RAM_REQUEST_COMPLETE => '1', RAM_DATA => x"0000", ROM_REQUEST_COMPLETE => '1', ROM_DATA => x"00");

	dut : entity work.pokeymax_atari
	generic map (cycle_length => cycle_length, pokeys => 2, enable_covox => 1, enable_psg => 1, enable_sample => 1,
		enable_copper => 1, enable_sio_fifo => 1, settings_store => store, save_logic => save_logic, sample_ram_fast_bits => fast_bits,
		board => "TBENCH")
	port map (
		CLK => clk, RESET_N => reset_n, ENABLE_CYCLE => enable,
		REQUEST => pokey_request, ADDR => pokey_addr, WRITE_N => pokey_write_n, DATA_IN => atari_wdata,
		ACK => pokey_ack, DATA_OUT => pokey_do, CACHE_DATA_OUT => cache_do, IRQ_N => open,
		PAL => '1', SETTINGS => settings_in, SETTINGS_WRITE => atari_write, SETTINGS_WRITE_DATA => atari_write_data, MODE => mode_s, SIO_FIFO_SWITCH => fifo_s,
		SIO_RXD => sio_rxd, SIO_TXD => open, SIO_CLOCKIN_IN => '1', SIO_CLOCKIN_OUT => open, SIO_CLOCKIN_OE => open, SIO_CLOCKOUT => open,
		KEYBOARD_SCAN => open, KEYBOARD_RESPONSE => "11", POT_IN => x"00", POT_RESET => open,
		GTIA_SOUND => '0', SIO_AUDIO => x"00", AUDIO_L => audio_l, AUDIO_R => audio_r,
		SAMPLE_RAM_REQUEST => sr_request, SAMPLE_RAM_URGENT => sr_urgent, SAMPLE_RAM_READY => sr_ready, SAMPLE_RAM_ADDR => sr_addr,
		SAMPLE_RAM_WRITE_ENABLE => sr_write, SAMPLE_RAM_WRITE_DATA => sr_data, SAMPLE_RAM_READ_DATA => sr_read_data);

	random_sdram : if own_port = 0 generate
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
	end generate;

	real_sdram : if own_port = 1 generate
		constant half : time := 4.348 ns;
		constant out_delay : time := 3 ns;
		signal clk_sdram, dram_clk, sdram_reset_n, sdram_read : std_logic := '0';
		signal req : sdram_request_array(0 to 1);
		signal rsp : sdram_response_array(0 to 1);
		signal c_addr, m_addr : std_logic_vector(12 downto 0);
		signal c_ctl, m_ctl : std_logic_vector(8 downto 0) := (others => '0');
		signal dq : std_logic_vector(15 downto 0);
	begin
		process
		begin
			wait for half; clk_sdram <= '1'; clk <= not clk;
			wait for half; clk_sdram <= '0';
			if stop then wait; end if;
		end process;
		dram_clk <= transport not clk_sdram after out_delay;
		m_ctl <= transport c_ctl after out_delay;
		m_addr <= transport c_addr after out_delay;
		sdram_reset_n <= '1' after 50 ns;
		sr_mmu_request <= '0';
		sdram_read <= not sdram_write;

		cache : entity work.sdram_cache
		port map (CLK => clk, RESET_N => sdram_reset_n, DATA_IN => write_data, ADDRESS_IN => sdram_addr,
			READ_EN => sdram_read, WRITE_EN => sdram_write, REQUEST => sdram_request,
			BYTE_ACCESS => width_8, WORD_ACCESS => '0', LONGWORD_ACCESS => width_32,
			COMPLETE => sdram_complete, DATA_OUT => sdram_do, REQ => req(0), RSP => rsp(0));

		samples : entity work.sdram_byte_port
		generic map (base => "01" & "000" & x"00000")
		port map (CLK => clk, RESET_N => sdram_reset_n, REQUEST => sr_request, WRITE_ENABLE => sr_write, ADDR => sr_addr,
			WRITE_DATA => sr_data, READY => sr_ready, READ_DATA => sr_read_data, REQ => req(1), RSP => rsp(1));

		controller : entity work.sdram_multiport
		generic map (ports => 2, fast_command => 0, t_powerup_us => 2)
		port map (CLK_SYSTEM => clk, CLK_SDRAM => clk_sdram, RESET_N => sdram_reset_n, REQ => req, RSP => rsp,
			REFRESH => '0', READY => sdram_ready,
			SDRAM_ADDR => c_addr, SDRAM_DQ => dq, SDRAM_BA0 => c_ctl(0), SDRAM_BA1 => c_ctl(1), SDRAM_CKE => c_ctl(2),
			SDRAM_CS_N => c_ctl(3), SDRAM_RAS_N => c_ctl(4), SDRAM_CAS_N => c_ctl(5), SDRAM_WE_N => c_ctl(6),
			SDRAM_ldqm => c_ctl(7), SDRAM_udqm => c_ctl(8));

		chip : entity work.sdram_model
		generic map (unwritten => 0, init_file => "pattern.hex", check_init => false)
		port map (clk => dram_clk, cke => m_ctl(2), cs_n => m_ctl(3), ras_n => m_ctl(4), cas_n => m_ctl(5), we_n => m_ctl(6),
			ldqm => m_ctl(7), udqm => m_ctl(8), ba => m_ctl(1 downto 0), addr => m_addr, dq => dq);

		-- a copy of what is written, to compare with
		process(clk)
			variable a : natural;
		begin
			if rising_edge(clk) then
				if sdram_request = '1' and sdram_write = '1' then
					a := to_integer(unsigned(sdram_addr));
					for i in 0 to 3 loop
						if i = 0 or width_32 = '1' then mem(a + i) := write_data(8*i+7 downto 8*i); end if;
					end loop;
				end if;
				if sr_ready = '1' and sr_write = '1' then mem(16#780000# + to_integer(unsigned(sr_addr))) := sr_data; end if;
			end if;
		end process;
	end generate;

	-- ANTIC, a fetch in some of the cycles, from a pattern at $2000
	process
		variable s1 : positive := seed + 100; variable s2 : positive := 7;
		variable r : real;
		variable a, n : natural;
	begin
		wait until rising_edge(clk) and enable = '1';
		uniform(s1, s2, r);
		if noise and r < 0.5 then
			a := 16#2000# + integer(floor(r * 8000.0));
			antic_addr <= std_logic_vector(to_unsigned(a, 16));
			antic_fetch <= '1';
			n := 0;
			loop
				wait until rising_edge(clk);
				n := n + 1;
				exit when ready_antic = '1';
			end loop;
			slow_antic := maximum(slow_antic, n);
			assert memory_data = mem(a) report "ANTIC's data at " & integer'image(a) severity failure;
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
			assert dma_data = d report "DMA's data" severity failure;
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
			slow_cpu := maximum(slow_cpu, fetches + 1);
			if fetches + 1 > cycle_length then late_cpu := late_cpu + 1; end if;
			v := memory_data;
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
			variable times : positive := 1;
		begin
			if own_port = 1 and turbo = 1 then times := 4; end if; -- faster, so more to give the channels time
			for i in 1 to n * times loop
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
		-- the last write to a register of POKEY 1 or 2, from the freezer's copy
		procedure mirror(ad : natural; d : natural; what : string) is
		begin
			cpu(ad, false);
			assert unsigned(memory_cache_data) = d report what & ": " & to_hstring(memory_cache_data) severity failure;
		end procedure;
		procedure border(d : natural; what : string) is
		begin
			for i in 1 to 4 loop wait until rising_edge(clk); end loop;
			n := to_integer(unsigned(<< signal .tb_pokeymax_atari.dut.core.pokey1.fifo_on.border_reg : std_logic_vector(5 downto 0) >>));
			assert n = d report what & ": the border is " & integer'image(n) severity failure;
		end procedure;
		-- the data line of a load: the step it makes on the left and right outputs. Each bit is compared with the
		-- mean of the ones before and after it, as the DC blocker is still settling after a reset
		procedure loading(step_l, step_r : out integer) is
			type levels_type is array(0 to 12) of integer;
			variable l, r : levels_type;
			variable sum_l, sum_r : integer := 0;
		begin
			for i in levels_type'range loop                    -- 19200 baud, about 93 cycles per bit
				sio_rxd <= '1' when i mod 2 = 1 else '0';
				for j in 1 to 93 loop wait until rising_edge(clk) and enable = '1'; end loop;
				l(i) := to_integer(signed(audio_l)); r(i) := to_integer(signed(audio_r));
			end loop;
			for i in 0 to 4 loop
				sum_l := sum_l + l(2*i+3) - (l(2*i+2) + l(2*i+4)) / 2;
				sum_r := sum_r + r(2*i+3) - (r(2*i+2) + r(2*i+4)) / 2;
			end loop;
			sio_rxd <= '1';
			step_l := sum_l / 5; step_r := sum_r / 5;
		end procedure;
		procedure sio_noise is
			type steps_type is array(0 to 3) of integer;
			variable l, r : steps_type;
		begin
			loading(l(2), r(2));                               -- as after a reset
			report "loading: " & integer'image(l(2)) & " left, " & integer'image(r(2)) & " right";
			assert l(2) > 200 and r(2) > 200 report "loading is silent" severity failure;
			if mode = 0 then
				sta(16#D20C#, 16#3F#);
				for vol in 0 to 3 loop
					cpu(16#D213#, false);
					sta(16#D213#, vol * 64 + to_integer(unsigned(v(5 downto 0))));
					loading(l(vol), r(vol));
					report "loading at volume " & integer'image(vol) & ": " & integer'image(l(vol)) & " left, " & integer'image(r(vol)) & " right";
				end loop;
				assert abs(l(0)) < 20 and abs(r(0)) < 20 report "volume 0 is not silent" severity failure;
				for vol in 1 to 3 loop                             -- twice as loud each time, divided by 4 and 8 ($E4)
					assert abs(l(vol) - 128 * 2**vol) < 16 + 8 * 2**vol and abs(r(vol) - 64 * 2**vol) < 16 + 4 * 2**vol
						report "volume " & integer'image(vol) severity failure;
				end loop;
				sta(16#D20C#, 0);
			end if;
		end procedure;
		-- what the user's switches change
		procedure switches is
			variable high : integer := -32768;
			variable low : integer := 32767;
		begin
			sio_noise;
			border(16 * fifo, "after reset");
			sta(16#D200#, 16#55#); sta(16#D210#, 16#66#);
			mirror(16#D210#, 16#66#, "$D210");
			if mode = 2 then mirror(16#D200#, 16#66#, "one POKEY, everywhere");
			else mirror(16#D200#, 16#55#, "two POKEYs"); end if;

			if mode = 0 then
				check(16#D20C#, 1);
				sta(16#D20C#, 16#3F#);
				cpu(16#D220#, false);
				assert v(3) = fifo_s report "CAPABILITY2" severity failure;
				check(16#D21A#, 16#10# * fifo + 16#FF# * (1 - fifo));
				sta(16#D210#, 16#30#); border(16 * fifo, "the setting"); -- a program that writes FIFO on
				sta(16#D21A#, 16#08#); border(8 * fifo, "SIOBORDER");
				sta(16#D20C#, 0);
			else
				-- no config, and nothing but POKEY
				check(16#D20C#, 16#FF#); check(16#D21C#, 16#FF#);
				sta(16#D20C#, 16#3F#);
				check(16#D20C#, 16#FF#); 
				sta(16#D217#, 16#3F#);                        -- would be RESTRICT
				sta(16#D200#, 16#11#); sta(16#D210#, 16#12#);
				if mode = 2 then mirror(16#D200#, 16#12#, "still one POKEY");
				else mirror(16#D200#, 16#11#, "still two POKEYs"); mirror(16#D210#, 16#12#, "still two POKEYs"); end if;
				-- the other chips' places are POKEY 1's
				a := 16#D220#;
				while a < 16#D300# loop
					sta(a, a / 16 mod 256); mirror(16#D200#, a / 16 mod 256, "$" & to_hstring(to_unsigned(a, 16)));
					a := a + 16;
				end loop;
				-- and there is no covox at $D6xx, which would be a write to POKEY 1
				sta(16#D200#, 16#21#); sta(16#D600#, 16#77#); mirror(16#D200#, 16#21#, "covox");
			end if;
			-- the FIFO's own command works without the config
			sta(16#D20C#, 16#85#); border(5 * fifo, "$D20C");

			-- POKEY 1 plays, and with one POKEY it is the same on both sides
			sta(16#D208#, 0); sta(16#D20F#, 3); sta(16#D200#, 2); sta(16#D201#, 16#AF#);
			for i in 1 to 60000 loop
				wait until rising_edge(clk);
				high := maximum(high, to_integer(signed(audio_l)));
				low := minimum(low, to_integer(signed(audio_l)));
				assert mode /= 2 or audio_l = audio_r report "left and right" severity failure;
			end loop;
			assert high - low > 100 report "no sound: " & integer'image(low) & " to " & integer'image(high) severity failure;
		end procedure;
		-- pokeycfg's readFlash and writeFlash
		type words is array(natural range <>) of std_logic_vector(31 downto 0);
		variable word : std_logic_vector(31 downto 0);
		variable page : words(0 to 511);
		procedure flash_command(ad : natural; cfg : natural; read : natural) is
		begin
			sta(16#D21B#, cfg * 4 + 2 + read);
		end procedure;
		procedure read_flash(ad : natural; cfg : natural) is
			variable low : natural := (ad * 4) mod 256;
		begin
			sta(16#D21D#, low + 3); sta(16#D21E#, ad * 4 / 256);
			flash_command(ad, cfg, 1);
			for i in 3 downto 0 loop
				if i /= 3 then sta(16#D21D#, low + i); end if;
				cpu(16#D21F#, false);
				word(8*i+7 downto 8*i) := v;
			end loop;
		end procedure;
		procedure write_flash(ad : natural; cfg : natural; d : std_logic_vector(31 downto 0)) is
			variable low : natural := (ad * 4) mod 256;
		begin
			sta(16#D21D#, low); sta(16#D21E#, ad * 4 / 256);
			for i in 0 to 3 loop
				if i /= 0 then sta(16#D21D#, low + i); end if;
				sta(16#D21F#, to_integer(unsigned(d(8*i+7 downto 8*i))));
			end loop;
			flash_command(ad, cfg, 0);
		end procedure;
		procedure atari_reset is
		begin
			reset_n <= '0';
			for i in 1 to 20 loop wait until rising_edge(clk); end loop;
			reset_n <= '1';
			for i in 1 to 50 loop wait until rising_edge(clk); end loop;
		end procedure;
		procedure expect(d : std_logic_vector(63 downto 0); what : string) is
		begin
			for i in 1 to 4 loop wait until rising_edge(clk); end loop;
			assert stored = d report what & ": " & to_hstring(stored) & ", not " & to_hstring(d) severity failure;
		end procedure;
		-- the settings as PokeyMAX has them, with the machine's PAL (1)
		procedure live(word1, word0 : std_logic_vector(31 downto 0)) is
		begin
			sta(16#D20C#, 16#3F#);
			check(16#D210#, to_integer(unsigned(word0(7 downto 0) or x"20")));
			check(16#D212#, to_integer(unsigned(word0(15 downto 8))));
			check(16#D215#, to_integer(unsigned(word0(31 downto 24))));
			cpu(16#D217#, false); assert v(5 downto 0) = word1(13 downto 8) report "RESTRICT" severity failure;
			cpu(16#D219#, false); assert v(4 downto 0) = word1(28 downto 24) report "outputs" severity failure;
		end procedure;
		procedure store_test is
			constant old1 : std_logic_vector(31 downto 0) := x"1F003F22"; -- the defaults
			constant old0 : std_logic_vector(31 downto 0) := x"04BC5031";
			constant new1 : std_logic_vector(31 downto 0) := x"FD007511"; -- as pokeycfg has it, with ones in the unused bits
			constant new0 : std_logic_vector(31 downto 0) := x"7A83E415"; -- NTSC, and the machine is PAL
		begin
			expect(x"0000000000000000", "power on");
			live(old1, old0);
			cpu(16#D211#, false); assert v(6) = '1' report "CAPABILITY" severity failure;
			cpu(16#D217#, false); assert v(7) = '0' report "page 2" severity failure;
			cpu(16#D220#, false); assert v(5 downto 4) = "10" report "CAPABILITY2" severity failure;
			-- all of RESTRICT off changes neither
			sta(16#D217#, 0); cpu(16#D211#, false); assert v(6) = '1' report "CAPABILITY, restricted" severity failure;
			cpu(16#D220#, false); assert v(5) = '1' report "CAPABILITY2, restricted" severity failure;
			sta(16#D217#, 16#3F#);
			read_flash(0, 0); assert word = old0 report "word 0 before" severity failure;
			read_flash(1, 0); assert word = old1 report "word 1 before" severity failure;

			-- Store of pokeycfg 1.7: back up the page, unprotect, erase, write and verify it all
			for i in 2 to 511 loop read_flash(i, 0); page(i) := word; end loop;
			assert page(2) = x"FFFFFFFF" and page(511) = x"FFFFFFFF" report "the rest of the page" severity failure;
			read_flash(1, 1); write_flash(1, 1, word or x"007FFFFF");
			read_flash(1, 1); write_flash(1, 1, (word or x"00700000") and x"FFF00000");
			read_flash(0, 1); assert word(1 downto 0) = "00" report "busy" severity failure;
			expect(x"0000000000000000", "the control area");
			page(0) := new0; page(1) := new1;
			for i in 0 to 511 loop write_flash(i, 0, page(i)); end loop;
			for i in 0 to 511 loop
				read_flash(i, 0);
				assert word = page(i) report "verify at " & integer'image(i) & ": " & to_hstring(word) severity failure;
			end loop;
			expect(new1 & new0, "stored");
			-- and of 1.8, which knows from CAPABILITY2 that it needs only the two words
			write_flash(0, 0, not new0); write_flash(1, 0, not new1);
			read_flash(0, 0); assert word = not new0 report "word 0 of 1.8" severity failure;
			read_flash(1, 0); assert word = not new1 report "word 1 of 1.8" severity failure;
			write_flash(0, 0, new0); write_flash(1, 0, new1);
			expect(new1 & new0, "stored by 1.8");
			write_flash(16#2000#, 0, x"12345678"); write_flash(16#101#, 0, x"12345678"); -- a core update
			expect(new1 & new0, "a write elsewhere");
			live(old1, old0);                                 -- not in use yet
			sta(16#D212#, 16#11#);                            -- an Apply
			expect(new1 & new0, "Apply");

			atari_reset; live(new1, new0); expect(new1 & new0, "after a reset");
			sta(16#D20C#, 0);

			-- stereo and mono: the defaults, and the settings stay
			for m in 1 to 2 loop
				mode_now <= m; atari_reset;
				assert << signal .tb_pokeymax_atari.dut.core.config.post_divide_reg : std_logic_vector(7 downto 0) >> = old0(15 downto 8) report "just POKEYs" severity failure;
				sta(16#D20C#, 16#3F#); write_flash(0, 0, x"55555555"); -- to POKEY
				expect(new1 & new0, "just POKEYs");
			end loop;
			mode_now <= 0; atari_reset; live(new1, new0);
			-- the config window has to be open
			sta(16#D20C#, 0); write_flash(0, 0, x"55555555"); expect(new1 & new0, "window closed");

			-- the firmware: 16 bits at a time, then all
			host_data <= x"1111222233334444"; host_write <= "0100"; wait until rising_edge(clk); host_write <= "0000";
			expect(new1(31 downto 16) & x"2222" & new0, "16 bits");
			host_write <= "1111"; wait until rising_edge(clk); host_write <= "0000";
			expect(x"1111222233334444", "64 bits");
			atari_reset; live(x"11112222", x"33334444");
			host_data <= (others => '0'); host_write <= "1111"; wait until rising_edge(clk); host_write <= "0000";
			atari_reset; live(old1, old0);
			sta(16#D20C#, 0);
		end procedure;
	begin
		for i in 16#2000# to 16#3FFF# loop mem(i) := std_logic_vector(to_unsigned((i * 7 + i / 256) mod 256, 8)); end loop;
		for i in 1 to 10 loop wait until rising_edge(clk); end loop;
		if sdram_ready = '0' then wait until sdram_ready = '1'; end if;
		for i in 1 to 600 loop wait until rising_edge(clk); end loop; -- the cache clears its tags
		wait until rising_edge(clk);
		power_n <= '1';
		reset_n <= '1';
		noise <= calm = 0 and store = 0; -- a reset in the middle of an SDRAM access is not for this model
		for i in 1 to 50 loop wait until rising_edge(clk); end loop;

		if store = 1 then
			store_test;
			report "PASSED store";
			stop <= true;
			finish;
		end if;

		if mode /= 0 or fifo = 0 then
			switches;
			report "PASSED mode " & integer'image(mode) & " fifo " & integer'image(fifo);
			stop <= true;
			finish;
		end if;

		-- the settings from the port, with the machine's PAL
		check(16#D20C#, 1);
		sta(16#D200#, 16#55#); sta(16#D210#, 16#66#);
		sta(16#D20C#, 16#3F#);
		check(16#D210#, 16#30#); check(16#D212#, 16#E4#); check(16#D213#, 16#8F#); check(16#D217#, 16#5F#);
		check(16#D211#, 2#00111001#);                    -- two POKEYs, PSG, covox and samples
		for i in version'range loop                        -- the version string, as pokeycfg reads it
			sta(16#D214#, i - 1); check(16#D214#, character'pos(version(i)));
		end loop;
		sta(16#D212#, 16#50#); check(16#D212#, 16#50#);  -- and they can be changed
		sta(16#D20C#, 0);
		-- the freezer's copy of POKEY's registers: the config window's writes aren't in it
		wait until rising_edge(clk); cpu(16#D200#, false);
		assert memory_cache_data = x"55" report "POKEY 1's mirror" severity failure;
		cpu(16#D210#, false);
		assert memory_cache_data = x"66" report "POKEY 2's mirror" severity failure;
		cpu(16#D212#, false);
		assert memory_cache_data /= x"50" report "the mirror has a setting" severity failure;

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
		assert unsigned(memory_data) = (sum + 128) mod 256 report "the copper's sum" severity failure;
		-- (the ideal engine has no copper: look at the SDRAM)
		for i in 0 to 39 loop
			assert mem(16#783100# + i) = x"F7" report "the copper's STORE " & integer'image(i) severity failure;
		end loop;

		if turbo = 0 then
			report "slowest access: 6502 " & integer'image(slow_cpu) & ", ANTIC " & integer'image(slow_antic) & " of " & integer'image(cycle_length)
				& " clocks. The 6502 was late " & integer'image(late_cpu) & " times";
		end if;
		assert late_cpu = 0 or not(calm = 1 and own_port = 1 and turbo = 0) report "the 6502 was late" severity failure;
		report "PASSED";
		stop <= true;
		finish;
	end process;
end architecture;
