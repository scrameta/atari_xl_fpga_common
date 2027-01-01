-- The whole core (6502, ANTIC, GTIA, memory) runs a program from ROM. Writes the picture to a file: one row for each line, and
-- for each half colour clock the colour and a digit with blank (4), horizontal sync (2) and vertical sync (1)
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use std.textio.all; use std.env.finish;
entity tb_frame is generic (romfile, o : string; pal_g : integer := 0; lines : integer := 300; cl : integer := 16); end entity;
architecture sim of tb_frame is
	type mem_t is array(natural range <>) of std_logic_vector(7 downto 0);
	impure function load return mem_t is
		type file_t is file of character; file f : file_t open read_mode is romfile; variable c : character; variable m : mem_t(0 to 16383);
	begin for i in m'range loop read(f,c); m(i) := std_logic_vector(to_unsigned(character'pos(c),8)); end loop; return m; end;
	constant rom : mem_t(0 to 16383) := load;
	signal clk, reset_n : std_logic := '0';
	signal sdram_request, sdram_write, ram_request, ram_write, mem_complete, rom_request, rom_complete : std_logic := '0';
	signal sdram_addr : std_logic_vector(22 downto 0); signal ram_addr : std_logic_vector(18 downto 0); signal rom_addr : std_logic_vector(21 downto 0);
	signal mem_do : std_logic_vector(31 downto 0) := (others=>'0'); signal rom_do, colour : std_logic_vector(7 downto 0) := (others=>'0');
	signal write_data : std_logic_vector(31 downto 0);
	signal vs, hs, blank, sof, odd, pal : std_logic;
begin
	clk <= not clk after 5 ns; reset_n <= '1' after 200 ns; pal <= '1' when pal_g=1 else '0';
	core : entity work.atari800core
	generic map (cycle_length=>cl, stereo=>0, enable_vbxe=>0)
	port map (
		CLK=>clk, RESET_N=>reset_n, VIDEO_VS=>vs, VIDEO_HS=>hs, GTIA_COLOUR=>colour, VIDEO_BLANK=>blank, VIDEO_START_OF_FIELD=>sof, VIDEO_ODD_LINE=>odd,
		SIO_AUDIO=>x"00", CA1_IN=>'1', CB1_IN=>'1', CA2_IN=>'1', CB2_IN=>'1', PORTA_IN=>x"FF", PORTB_IN=>x"FF",
		KEYBOARD_RESPONSE=>"11", POT_IN=>x"00", PBI_ROM_DO=>x"FF", PBI_SNOOP_DATA=>open,
		PBI_REQUEST_COMPLETE=>'1', PBI_DISABLE=>'0', PBI_TAKEOVER=>'0', PBI_RELEASE=>'0', CART_RD5=>'0', PBI_MPD_N=>'1', SIO_RXD=>'1',
		CONSOL_OPTION=>'0', CONSOL_SELECT=>'0', CONSOL_START=>'0', GTIA_TRIG=>"1111", ANTIC_LIGHTPEN=>'1',
		SDRAM_REQUEST=>sdram_request, SDRAM_REQUEST_COMPLETE=>mem_complete, SDRAM_WRITE_ENABLE=>sdram_write, SDRAM_ADDR=>sdram_addr, SDRAM_DO=>mem_do,
		RAM_ADDR=>ram_addr, RAM_DO=>mem_do(15 downto 0), RAM_REQUEST=>ram_request, RAM_REQUEST_COMPLETE=>mem_complete, RAM_WRITE_ENABLE=>ram_write,
		ROM_ADDR=>rom_addr, ROM_DO=>rom_do, ROM_REQUEST=>rom_request, ROM_REQUEST_COMPLETE=>rom_complete, PBI_WRITE_DATA=>write_data,
		DMA_FETCH=>'0', DMA_READ_ENABLE=>'0', DMA_32BIT_WRITE_ENABLE=>'0', DMA_16BIT_WRITE_ENABLE=>'0', DMA_8BIT_WRITE_ENABLE=>'0',
		DMA_ADDR=>x"000000", DMA_WRITE_DATA=>x"00000000", RAM_SELECT=>"000", CART_EMULATION_SELECT=>"000000", PAL=>pal, ROM_IN_RAM=>'0', THROTTLE_COUNT_6502=>"000001", HALT=>'0',
		TURBO_VBLANK_ONLY=>'0', freezer_enable=>'0', freezer_activate=>'0', ATARI800MODE=>'0');
	process(clk)
		variable ram : mem_t(0 to 65535) := (others=>x"00"); variable i : integer;
		file f : text open write_mode is o; variable l : line; variable n : integer := 0; variable k : integer := 0;
	begin
		if rising_edge(clk) then
			rom_complete <= rom_request; if rom_request='1' then rom_do <= rom(to_integer(unsigned(rom_addr(13 downto 0)))); end if;
			mem_complete <= sdram_request or ram_request;
			if (sdram_request or ram_request)='1' then
				if ram_request='1' then i := to_integer(unsigned(ram_addr(15 downto 0))); else i := to_integer(unsigned(sdram_addr(15 downto 0))); end if;
				mem_do(7 downto 0) <= ram(i);
				if (ram_request and ram_write)='1' or (sdram_request and sdram_write)='1' then
					ram(i) := write_data(7 downto 0);
					if i>=16#600# and i<16#610# then report "result " & to_hstring(to_unsigned(i,16)) & " " & to_hstring(write_data(7 downto 0)) & " line " & integer'image(k) & " cycle " & integer'image(n/cl); end if;
				end if;
			end if;
			if reset_n='1' then
				if n mod (cl/4) = 0 then
					hwrite(l, colour); hwrite(l, std_logic_vector'('0'&blank&hs&vs));
				end if;
				n := n+1;
				if n=114*cl then n := 0; k := k+1; writeline(f,l); if k=lines then finish; end if; end if;
			end if;
		end if;
	end process;
end architecture;
