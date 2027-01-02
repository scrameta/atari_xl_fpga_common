-- Full-core simulation testbench for Step 4: boots atari800core with enable_65816=1,
-- enable_cpu_cache=1, registered_decoder=1 in both 6502 mode (RAPIDUS_SWITCH=0) and
-- 65816 mode (RAPIDUS_SWITCH=1), verifying boot, native 16-bit 65816 execution,
-- WSYNC/ANTIC RDY, DLI (NMI), POKEY timer IRQ, and PORTB bank switching.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.finish;
use work.firmware_address_pkg.all;

entity tb_65816_atari is
	generic (
		rapidus : integer := 1;      -- 0: 6502 mode, 1: 65816 mode
		turbo : integer := 1;        -- 1: 1.79 MHz, 32: full turbo
		reg_dec : integer := 1       -- 0 or 1
	);
end tb_65816_atari;

architecture tb of tb_65816_atari is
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

	signal clk : std_logic := '0';
	signal reset_n : std_logic := '0';
	signal rapidus_sw : std_logic;
	signal throttle : std_logic_vector(5 downto 0);

	signal ram_addr : std_logic_vector(18 downto 0);
	signal ram_do : std_logic_vector(15 downto 0) := (others => '0');
	signal ram_req, ram_done, ram_we, ram_w16 : std_logic := '0';
	signal ram_wdata : std_logic_vector(15 downto 0);

	signal rom_addr : std_logic_vector(21 downto 0);
	signal rom_do : std_logic_vector(7 downto 0) := x"FF";
	signal rom_req, rom_done, rom_we : std_logic := '0';
	signal rom_wdata : std_logic_vector(7 downto 0);

	signal sdram_req, sdram_done, sdram_rd, sdram_we : std_logic := '0';
	signal sdram_addr : std_logic_vector(22 downto 0);
	signal sdram_do : std_logic_vector(31 downto 0) := (others => '0');
	signal sdram_wdata : std_logic_vector(31 downto 0);
	signal sdram_width : std_logic_vector(2 downto 0);

	signal porta_out, porta_dir, portb_out, portb_dir : std_logic_vector(7 downto 0);
	signal porta_in, portb_in : std_logic_vector(7 downto 0);

	-- Exposed result bytes mirrored from $0400-$0407
	type res_t is array(0 to 7) of std_logic_vector(7 downto 0);
	signal res_bytes : res_t := (others => x"00");
begin
	clk <= not clk after 8726 ps; -- ~57.3 MHz (32 * 1.79 MHz)

	rapidus_sw <= '1' when rapidus = 1 else '0';
	throttle <= "100000" when turbo = 32 else "000001";

	porta_in <= (others => '1');
	portb_in <= (portb_out and portb_dir) or (x"FF" and not portb_dir);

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
		registered_decoder => reg_dec,
		enable_65816 => 1
	)
	port map (
		CLK => clk,
		RESET_N => reset_n,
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
		ANTIC_REFRESH => open,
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
		DMA_FETCH => '0',
		DMA_READ_ENABLE => '1',
		DMA_32BIT_WRITE_ENABLE => '0',
		DMA_16BIT_WRITE_ENABLE => '0',
		DMA_8BIT_WRITE_ENABLE => '0',
		DMA_ADDR => (others => '0'),
		DMA_WRITE_DATA => (others => '0'),
		MEMORY_READY_DMA => open,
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
		RAPIDUS_SWITCH => rapidus_sw,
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

	-- Simple 1-clock SRAM, ROM, and dummy SDRAM backing memories
	process(clk)
		variable ram : mem_t(0 to 131071) := (others => x"00");
		variable a : integer;
	begin
		if rising_edge(clk) then
			ram_done <= '0';
			if ram_req = '1' then
				a := to_integer(unsigned(ram_addr(16 downto 0)));
				ram_done <= '1';
				if ram_we = '1' then
					ram(a) := ram_wdata(7 downto 0);
					if a >= 16#0400# and a <= 16#0407# then
						res_bytes(a - 16#0400#) <= ram_wdata(7 downto 0);
					end if;
				end if;
				ram_do <= x"00" & ram(a);
			end if;

			rom_done <= '0';
			if rom_req = '1' then
				a := to_integer(unsigned(rom_addr(13 downto 0)));
				rom_done <= '1';
				rom_do <= rom_data_init(a);
			end if;

			sdram_done <= '0';
			if sdram_req = '1' then
				sdram_done <= '1';
				sdram_do <= (others => '1');
			end if;
		end if;
	end process;

	-- Stimulus & verification
	process
		variable cyc : integer := 0;
	begin
		reset_n <= '0';
		for i in 1 to 100 loop
			wait until rising_edge(clk);
		end loop;
		reset_n <= '1';

		-- Wait up to ~20 ms (enough for PAL display list + >=2 DLIs + >=2 POKEY IRQs)
		while res_bytes(7) /= x"AA" and cyc < 1200000 loop
			wait until rising_edge(clk);
			cyc := cyc + 1;
		end loop;

		report "DONE rapidus=" & integer'image(rapidus)
			& " turbo=" & integer'image(turbo)
			& " reg_dec=" & integer'image(reg_dec)
			& " clocks=" & integer'image(cyc)
			& " res=" & to_hstring(res_bytes(0))
			& " " & to_hstring(res_bytes(1))
			& " " & to_hstring(res_bytes(2))
			& " " & to_hstring(res_bytes(3))
			& " dli=" & to_hstring(res_bytes(4))
			& " irq=" & to_hstring(res_bytes(5))
			& " bank=" & to_hstring(res_bytes(6))
			& " done=" & to_hstring(res_bytes(7));

		assert res_bytes(7) = x"AA" report "Test ROM did not finish!" severity failure;
		assert unsigned(res_bytes(4)) >= 2 report "Expected >= 2 DLI NMIs!" severity failure;
		assert unsigned(res_bytes(5)) >= 2 report "Expected >= 2 POKEY IRQs!" severity failure;
		assert res_bytes(6) = x"C7" report "PORTB extended bank test failed!" severity failure;

		if rapidus = 1 then
			assert res_bytes(0) = x"42" report "Expected 65816 CPU ($42)!" severity failure;
			assert res_bytes(1) = x"79" and res_bytes(2) = x"35" report "16-bit native ADC failed!" severity failure;
			assert res_bytes(3) = x"9E" report "16-bit native stack/X/Y failed!" severity failure;
		else
			assert res_bytes(0) = x"41" report "Expected 6502 CPU ($41)!" severity failure;
			assert res_bytes(1) = x"00" and res_bytes(2) = x"00" and res_bytes(3) = x"00"
				report "Unexpected native result in 6502 mode!" severity failure;
		end if;

		report "PASSED";
		finish;
	end process;
end tb;
