-- Full-core simulation testbench for Step 5: atari800core with enable_65816=1,
-- enable_65816_cache=1, registered_decoder=1 connected to real sdram_multiport
-- and sdram_model (32MB SDRAM).
--
-- Verifies:
--   1. 15MB linear fast RAM ($01-$7F in Bank 2, $80-$EF in Bank 1) + $F0/$FF open bus
--   2. OS ROM read-only cache protection
--   3. PORTB 128KB extended banking without cache clears
--   4. 32x cached speed on Bank 0 and Linear Bank $01 (~1 clock/hit vs ~4 uncached)
--   5. Dynamic 32x -> 1x write -> 32x read coherency (bank0_dirty_reg)
--   6. ZPU DMA write invalidation (CLEAR_CACHE)
--   7. ANTIC DLI / WSYNC + POKEY Timer 1 IRQ coherency with cached Bank 0 write-through
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.finish;
use work.firmware_address_pkg.all;
use work.sdram_pkg.all;

entity tb_65816_cache is
	generic (
		initial_turbo : integer := 32 -- 32: start at 32x, 1: start at 1x
	);
end tb_65816_cache;

architecture tb of tb_65816_cache is
	constant half : time := 4.348 ns; -- ~115 MHz SDRAM / ~57.5 MHz core
	constant out_delay : time := 3 ns;

	type mem_t is array(natural range <>) of std_logic_vector(7 downto 0);

	impure function load_rom(path : string) return mem_t is
		type char_file is file of character;
		file f : char_file open read_mode is path;
		variable c : character;
		variable r : mem_t(0 to 16383) := (others => x"EA");
		variable i : integer := 0;
	begin
		while not endfile(f) and i < 16384 loop
			read(f, c);
			r(i) := std_logic_vector(to_unsigned(character'pos(c), 8));
			i := i + 1;
		end loop;
		return r;
	end function;

	constant rom_data_init : mem_t(0 to 16383) := load_rom("program.bin");

	signal clk, clk_sdram, dram_clk : std_logic := '0';
	signal reset_n, sdram_ready, core_reset_n : std_logic := '0';
	signal finished : boolean := false;
	signal throttle : std_logic_vector(5 downto 0) := "100000";

	-- Internal SRAM/ROM backing Atari Bank 0
	signal ram_addr : std_logic_vector(18 downto 0);
	signal ram_do : std_logic_vector(15 downto 0) := (others => '0');
	signal ram_req, ram_done, ram_we, ram_w16 : std_logic := '0';
	signal ram_wdata : std_logic_vector(15 downto 0);

	signal rom_addr : std_logic_vector(21 downto 0);
	signal rom_do : std_logic_vector(7 downto 0) := x"FF";
	signal rom_req, rom_done, rom_we : std_logic := '0';
	signal rom_wdata : std_logic_vector(7 downto 0);

	-- Atari SDRAM (unused for 128KB internal RAM, tied ready)
	signal sdram_req, sdram_done, sdram_rd, sdram_we : std_logic := '0';
	signal sdram_addr : std_logic_vector(22 downto 0);
	signal sdram_do : std_logic_vector(31 downto 0) := (others => '0');
	signal sdram_wdata : std_logic_vector(31 downto 0);
	signal sdram_width : std_logic_vector(2 downto 0);

	-- 65816 SDRAM Port (connected to real sdram_multiport port 1)
	signal cpu816_sdram_valid, cpu816_sdram_write : std_logic;
	signal cpu816_sdram_addr : std_logic_vector(24 downto 2);
	signal cpu816_sdram_len : std_logic_vector(2 downto 0);
	signal cpu816_sdram_data : std_logic_vector(31 downto 0);
	signal cpu816_sdram_be : std_logic_vector(3 downto 0);
	signal cpu816_sdram_ready, cpu816_sdram_rvalid : std_logic;
	signal cpu816_sdram_rdata : std_logic_vector(31 downto 0);

	signal mp_req : sdram_request_array(0 to 1) := (others => sdram_request_none);
	signal mp_rsp : sdram_response_array(0 to 1);
	signal c_addr, m_addr : std_logic_vector(12 downto 0);
	signal c_ctl, m_ctl : std_logic_vector(8 downto 0) := (others => '0');
	signal dq : std_logic_vector(15 downto 0);
	signal antic_refresh : std_logic;

	-- ZPU DMA test signals
	signal dma_fetch, dma_read_en, dma_w8, dma_ready : std_logic := '0';
	signal dma_addr : firmware_address_t := (others => '0');
	signal dma_wdata : std_logic_vector(31 downto 0) := (others => '0');
	signal dma_trigger : std_logic := '0';

	signal porta_out, porta_dir, portb_out, portb_dir : std_logic_vector(7 downto 0);
	signal porta_in, portb_in : std_logic_vector(7 downto 0);

	type res_t is array(0 to 15) of std_logic_vector(7 downto 0);
	signal res_bytes : res_t := (others => x"00");
	signal phase_evt : std_logic_vector(7 downto 0) := x"00";
	signal phase_pulse : std_logic := '0';
begin
	process
	begin
		if finished then wait; end if;
		wait for half; clk_sdram <= '1'; clk <= not clk;
		wait for half; clk_sdram <= '0';
	end process;
	dram_clk <= transport not clk_sdram after out_delay;
	m_ctl <= transport c_ctl after out_delay;
	m_addr <= transport c_addr after out_delay;

	reset_n <= '1' after 100 ns;
	core_reset_n <= reset_n and sdram_ready;

	porta_in <= (others => '1');
	portb_in <= (portb_out and portb_dir) or (x"FF" and not portb_dir);

	-- Real 32MB SDRAM controller + chip model on Port 1 (Port 0 idle)
	mp_req(0) <= sdram_request_none;
	mp_req(1).valid <= cpu816_sdram_valid;
	mp_req(1).write <= cpu816_sdram_write;
	mp_req(1).addr  <= cpu816_sdram_addr;
	mp_req(1).len   <= cpu816_sdram_len;
	mp_req(1).data  <= cpu816_sdram_data;
	mp_req(1).be    <= cpu816_sdram_be;
	cpu816_sdram_ready  <= mp_rsp(1).ready;
	cpu816_sdram_rvalid <= mp_rsp(1).rvalid;
	cpu816_sdram_rdata  <= mp_rsp(1).rdata;

	sdram_ctrl : entity work.sdram_multiport
	generic map (
		ports => 2,
		row_width => 13,
		column_width => 9,
		fast_command => 0,
		max_wait => (0 => 32, 1 => 64),
		t_powerup_us => 2
	)
	port map (
		CLK_SYSTEM => clk,
		CLK_SDRAM => clk_sdram,
		RESET_N => reset_n,
		REQ => mp_req,
		RSP => mp_rsp,
		REFRESH => antic_refresh,
		READY => sdram_ready,
		SDRAM_ADDR => c_addr,
		SDRAM_DQ => dq,
		SDRAM_BA0 => c_ctl(0),
		SDRAM_BA1 => c_ctl(1),
		SDRAM_CKE => c_ctl(2),
		SDRAM_CS_N => c_ctl(3),
		SDRAM_RAS_N => c_ctl(4),
		SDRAM_CAS_N => c_ctl(5),
		SDRAM_WE_N => c_ctl(6),
		SDRAM_ldqm => c_ctl(7),
		SDRAM_udqm => c_ctl(8)
	);

	sdram_chip : entity work.sdram_model
	generic map (unwritten => 0, check_init => false)
	port map (
		clk => dram_clk,
		cke => m_ctl(2),
		cs_n => m_ctl(3),
		ras_n => m_ctl(4),
		cas_n => m_ctl(5),
		we_n => m_ctl(6),
		ldqm => m_ctl(7),
		udqm => m_ctl(8),
		ba => m_ctl(1 downto 0),
		addr => m_addr,
		dq => dq
	);

	dut : entity work.atari800core
	generic map (
		cycle_length => 32,
		video_bits => 8,
		palette => 0,
		enable_vbxe => 0,
		low_memory => 0,
		stereo => 0,
		covox => 0,
		internal_ram => 131072,
		ram_address_width => 19,
		enable_cpu_cache => 1,
		cpu_cache_size_bits => 12,
		registered_decoder => 1,
		enable_65816 => 1,
		enable_65816_cache => 1
	)
	port map (
		CLK => clk,
		RESET_N => core_reset_n,
		VIDEO_VS => open,
		VIDEO_HS => open,
		VIDEO_CS => open,
		VIDEO_B => open,
		VIDEO_G => open,
		VIDEO_R => open,
		GTIA_COLOUR => open,
		VIDEO_BLANK => open,
		VIDEO_BURST => open,
		VIDEO_START_OF_FIELD => open,
		VIDEO_ODD_LINE => open,
		AUDIO_L => open,
		AUDIO_R => open,
		SIO_AUDIO => x"00",
		POKEYMAX_SETTINGS_WRITE => open,
		POKEYMAX_SETTINGS_WRITE_DATA => open,
		CA1_IN => '1',
		CB1_IN => '1',
		CA2_IN => '1',
		CA2_OUT => open,
		CA2_DIR_OUT => open,
		CB2_IN => '1',
		CB2_OUT => open,
		CB2_DIR_OUT => open,
		PORTA_IN => porta_in,
		PORTA_OUT => porta_out,
		PORTA_DIR_OUT => porta_dir,
		PORTB_IN => portb_in,
		PORTB_OUT => portb_out,
		PORTB_DIR_OUT => portb_dir,
		KEYBOARD_RESPONSE => "11",
		KEYBOARD_SCAN => open,
		POT_IN => x"00",
		POT_RESET => open,
		ENABLE_179_EARLY => open,
		PBI_ADDR => open,
		PBI_WRITE_ENABLE => open,
		PBI_SNOOP_DATA => open,
		PBI_SNOOP_READY => open,
		PBI_WRITE_DATA => open,
		PBI_ROM_DO => x"FF",
		PBI_REQUEST => open,
		PBI_TAKEOVER => '0',
		PBI_REQUEST_COMPLETE => '0',
		PBI_DISABLE => '1',
		CART_RD5 => '0',
		PBI_MPD_N => '1',
		SIO_RXD => '1',
		SIO_TXD => open,
		SIO_CLOCKIN_OUT => open,
		SIO_CLOCKIN_OE => open,
		SIO_CLOCKOUT => open,
		CONSOL_OPTION => '1',
		CONSOL_SELECT => '1',
		CONSOL_START => '1',
		GTIA_TRIG => "1111",
		ANTIC_LIGHTPEN => '1',
		ANTIC_REFRESH => antic_refresh,
		ANTIC_TURBO => open,
		SDRAM_REQUEST => sdram_req,
		SDRAM_REQUEST_COMPLETE => sdram_done,
		SDRAM_READ_ENABLE => sdram_rd,
		SDRAM_WRITE_ENABLE => sdram_we,
		SDRAM_ADDR => sdram_addr,
		SDRAM_DO => sdram_do,
		SDRAM_WRITE_DATA => sdram_wdata,
		SDRAM_WIDTH => sdram_width,
		FIRMWARE_SDRAM_REQUEST => open,
		FIRMWARE_SDRAM_WRITE_ENABLE => open,
		FIRMWARE_SDRAM_ADDR => open,
		FIRMWARE_SDRAM_WRITE_DATA => open,
		FIRMWARE_SDRAM_WIDTH => open,
		SAMPLE_RAM_REQUEST => open,
		SAMPLE_RAM_ADDR => open,
		SAMPLE_RAM_WRITE_ENABLE => open,
		SAMPLE_RAM_WRITE_DATA => open,
		CPU816_SDRAM_VALID => cpu816_sdram_valid,
		CPU816_SDRAM_WRITE => cpu816_sdram_write,
		CPU816_SDRAM_ADDR => cpu816_sdram_addr,
		CPU816_SDRAM_LEN => cpu816_sdram_len,
		CPU816_SDRAM_DATA => cpu816_sdram_data,
		CPU816_SDRAM_BE => cpu816_sdram_be,
		CPU816_SDRAM_READY => cpu816_sdram_ready,
		CPU816_SDRAM_RVALID => cpu816_sdram_rvalid,
		CPU816_SDRAM_RDATA => cpu816_sdram_rdata,
		RAM_ADDR => ram_addr,
		RAM_DO => ram_do,
		RAM_REQUEST => ram_req,
		RAM_REQUEST_COMPLETE => ram_done,
		RAM_WRITE_ENABLE => ram_we,
		RAM_WRITE_DATA => ram_wdata,
		RAM_WIDTH_16BIT => ram_w16,
		ROM_ADDR => rom_addr,
		ROM_DO => rom_do,
		ROM_REQUEST => rom_req,
		ROM_REQUEST_COMPLETE => rom_done,
		ROM_WRITE_ENABLE => rom_we,
		ROM_WRITE_DATA => rom_wdata,
		DMA_FETCH => dma_fetch,
		DMA_READ_ENABLE => dma_read_en,
		DMA_32BIT_WRITE_ENABLE => '0',
		DMA_16BIT_WRITE_ENABLE => '0',
		DMA_8BIT_WRITE_ENABLE => dma_w8,
		DMA_ADDR => dma_addr,
		DMA_WRITE_DATA => dma_wdata,
		MEMORY_READY_DMA => dma_ready,
		DMA_MEMORY_DATA => open,
		vbxe_vram_addr => open,
		vbxe_vram_data => open,
		vbxe_vram_request => open,
		vbxe_vram_wr_en => open,
		vbxe_vram_stream => open,
		vbxe_overlay_next => open,
		vbxe_xdl_next => open,
		vbxe_map_next => open,
		vbxe_read_ahead => open,
		vbxe_drop => open,
		vbxe_memac_addr => open,
		vbxe_memac_data => open,
		vbxe_memac_request => open,
		vbxe_memac_wr_en => open,
		vbxe_blitter_addr => open,
		vbxe_blitter_data => open,
		vbxe_blitter_request => open,
		vbxe_blitter_wr_en => open,
		RAM_SELECT => "001", -- 128KB XL/XE
		CART_EMULATION_SELECT => "000000",
		PAL => '1',
		ROM_IN_RAM => '0',
		THROTTLE_COUNT_6502 => throttle,
		HALT => '0',
		TURBO_VBLANK_ONLY => '0',
		freezer_enable => '0',
		freezer_activate => '0',
		ATARI800MODE => '0',
		RAPIDUS_SWITCH => '1',
		freezer_state_out => open,
		state_reg_out => open,
		memory_ready_antic_out => open,
		memory_ready_cpu_out => open,
		shared_enable_out => open,
		nmi_n_out => open,
		irq_n_out => open,
		rdy_out => open,
		AN_out => open
	);

	-- 128KB internal SRAM + 16KB OS ROM backing store
	process(clk)
		variable ram : mem_t(0 to 131071) := (others => x"00");
		variable a : integer;
	begin
		if rising_edge(clk) then
			ram_done <= '0';
			phase_pulse <= '0';
			if ram_req = '1' then
				a := to_integer(unsigned(ram_addr(16 downto 0)));
				ram_done <= '1';
				if ram_we = '1' then
					ram(a) := ram_wdata(7 downto 0);
					if a >= 16#0400# and a <= 16#040F# then
						res_bytes(a - 16#0400#) <= ram_wdata(7 downto 0);
						if a = 16#0408# then
							phase_evt <= ram_wdata(7 downto 0);
							phase_pulse <= '1';
						end if;
					end if;
				end if;
				ram_do <= x"00" & ram(a);
			end if;

			rom_done <= '0';
			if rom_req = '1' then
				rom_done <= '1';
				rom_do <= rom_data_init(to_integer(unsigned(rom_addr(13 downto 0))));
			end if;

			sdram_done <= '0';
			if sdram_req = '1' then
				sdram_done <= '1';
				sdram_do <= (others => '0');
			end if;
		end if;
	end process;

	-- ZPU DMA write responder for Test 8 (writes $44 to Atari RAM $0510)
	process
	begin
		wait until rising_edge(clk) and dma_trigger = '1';
		dma_fetch <= '1';
		dma_read_en <= '0';
		dma_w8 <= '1';
		dma_addr <= zpu_address(x"000510"); -- Atari window $000000-$00FFFF -> $0510
		dma_wdata <= x"44444444";
		wait until rising_edge(clk) and dma_ready = '1';
		dma_fetch <= '0';
		dma_w8 <= '0';
	end process;

	-- Monitor phases, benchmark timings, dynamic speed switch, and final result
	process
		variable cyc : integer := 0;
		variable b0_start, b0_clks : integer := 0;
		variable b1_start, b1_clks : integer := 0;
	begin
		if initial_turbo = 32 then
			throttle <= "100000";
		else
			throttle <= "000001";
		end if;

		wait until core_reset_n = '1';
		loop
			wait until rising_edge(clk);
			cyc := cyc + 1;
			dma_trigger <= '0';

			if phase_pulse = '1' then
				case phase_evt is
					when x"01" => b0_start := cyc;
					when x"02" => b0_clks := cyc - b0_start;
						report "BENCH Bank0 (2047 CPU cycles): " & integer'image(b0_clks) & " core clocks";
					when x"03" => b1_start := cyc;
					when x"04" => b1_clks := cyc - b1_start;
						report "BENCH Bank$01 linear SDRAM (2559 CPU cycles): " & integer'image(b1_clks) & " core clocks";
					when x"05" => throttle <= "000001"; -- switch 32x -> 1x
					when x"06" => throttle <= "100000"; -- switch 1x -> 32x
					when x"07" => dma_trigger <= '1';   -- ZPU DMA write $44 -> $0510
					when others => null;
				end case;
			end if;

			if res_bytes(15) = x"EE" then
				assert false report "STEP 5 TEST FAILED with fail_code=0x" & to_hstring(res_bytes(14)) &
					" at cyc=" & integer'image(cyc) severity failure;
			end if;

			if res_bytes(15) = x"AA" then
				assert res_bytes(0) = x"42" report "Bad CPU ID" severity failure;
				assert res_bytes(1) = x"A1" report "Linear RAM test did not pass" severity failure;
				assert res_bytes(2) = x"A2" report "ROM protect test did not pass" severity failure;
				assert res_bytes(3) = x"A3" report "PORTB bank test did not pass" severity failure;
				assert unsigned(res_bytes(4)) >= 2 report "DLI count < 2" severity failure;
				assert unsigned(res_bytes(5)) >= 2 report "IRQ count < 2" severity failure;
				assert res_bytes(6) = x"A6" report "1x<->32x switch coherency did not pass" severity failure;
				assert res_bytes(7) = x"A7" report "DMA invalidation did not pass" severity failure;

				-- At 32x, cached Bank 0 loop (2047 CPU cyc) and Bank $01 loop (2559 CPU cyc)
				-- must run near 1 clock/CPU-cycle (< 3500 clocks; uncached would be > 8000!).
				if initial_turbo = 32 then
					assert b0_clks > 0 and b0_clks < 3500
						report "Bank0 cached benchmark too slow: " & integer'image(b0_clks) & " clocks" severity failure;
					assert b1_clks > 0 and b1_clks < 3500
						report "Bank$01 cached benchmark too slow: " & integer'image(b1_clks) & " clocks" severity failure;
				end if;

				report "STEP 5 ALL PASSED: cyc=" & integer'image(cyc) &
					" b0_clks=" & integer'image(b0_clks) &
					" b1_clks=" & integer'image(b1_clks) &
					" dli=" & integer'image(to_integer(unsigned(res_bytes(4)))) &
					" irq=" & integer'image(to_integer(unsigned(res_bytes(5))));
				finished <= true;
				finish;
			end if;

			if cyc > 600000 then
				assert false report "TIMEOUT at cyc=" & integer'image(cyc) &
					" res0..7=" & to_hstring(res_bytes(0)) & "," & to_hstring(res_bytes(1)) & "," &
					to_hstring(res_bytes(2)) & "," & to_hstring(res_bytes(3)) & "," &
					to_hstring(res_bytes(4)) & "," & to_hstring(res_bytes(5)) & "," &
					to_hstring(res_bytes(6)) & "," & to_hstring(res_bytes(7)) &
					" phase=" & to_hstring(res_bytes(8))
					severity failure;
			end if;
		end loop;
	end process;
end tb;
