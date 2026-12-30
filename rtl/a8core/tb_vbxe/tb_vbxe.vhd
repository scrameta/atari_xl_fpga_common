-- Runs a small 6502 program on the whole core, twice side by side:
--   a: enable_vbxe=0 with palette=1, but VBXE_SWITCH=1, which must do nothing
--   b: enable_vbxe=1 with VBXE_SWITCH=sw
-- With sw=0 the two must give the same picture and results. With sw=1, b's registers, MEMAC, blitter and
-- overlay are checked. The program is, with VBXE at $D640:
--   $0600,$0601: core version. $0602: byte written and read through MEMAC. $0603: the RAM underneath it
--   palette 1, colour 7 set to $80,$40,$C0. XDL and blitter list copied to VRAM $00000 and $00020
--   blitter fills VRAM $00100-$002FF with 7. $0604,$0605,$0606: blitter busy, irq, and irq after clearing it
--   XDL on, COLBK=$34, $0607=$EE
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_vbxe_system is
	generic (enable_vbxe : integer; palette : integer; cycle_length : integer; split : integer := 0; turbo : integer := 1; menu : boolean := false);
	port (
		clk, reset_n, vbxe_switch : in std_logic;
		r, g, b : out std_logic_vector(7 downto 0);
		vs, hs, blank : out std_logic;
		results : out std_logic_vector(63 downto 0) := (others=>'0');
		vram_5000 : out std_logic_vector(7 downto 0) := (others=>'0');
		-- for tb_vbxe_menu
		halt : in std_logic := '0';
		dma_start, dma_write : in std_logic := '0'; -- one byte, dma_start until dma_done
		dma_addr : in std_logic_vector(15 downto 0) := (others=>'0');
		dma_data : in std_logic_vector(7 downto 0) := (others=>'0');
		dma_done : out std_logic := '0';
		dma_q : out std_logic_vector(7 downto 0) := (others=>'0');
		count : out integer := 0; -- INCs of VRAM $4000
		bad : out integer := 0 -- writes that went to the wrong memory
	);
end tb_vbxe_system;

architecture sim of tb_vbxe_system is
	type mem_t is array(natural range <>) of std_logic_vector(7 downto 0);
	constant code : mem_t := (
    x"78",x"D8",x"A2",x"FF",x"9A",x"AD",x"40",x"D6",x"8D",x"00",x"06",x"AD",x"41",x"D6",x"8D",x"01",
    x"06",x"A9",x"55",x"8D",x"00",x"40",x"A9",x"48",x"8D",x"5E",x"D6",x"A9",x"85",x"8D",x"5F",x"D6",
    x"A9",x"A5",x"8D",x"00",x"40",x"AD",x"00",x"40",x"8D",x"02",x"06",x"A9",x"00",x"8D",x"5F",x"D6",
    x"AD",x"00",x"40",x"8D",x"03",x"06",x"A9",x"07",x"8D",x"44",x"D6",x"A9",x"01",x"8D",x"45",x"D6",
    x"A9",x"80",x"8D",x"46",x"D6",x"A9",x"40",x"8D",x"47",x"D6",x"A9",x"C0",x"8D",x"48",x"D6",x"A9",
    x"80",x"8D",x"5F",x"D6",x"A2",x"00",x"BD",x"00",x"E1",x"9D",x"00",x"40",x"E8",x"E0",x"40",x"D0",
    x"F5",x"A9",x"00",x"8D",x"5F",x"D6",x"A9",x"01",x"8D",x"54",x"D6",x"A9",x"20",x"8D",x"50",x"D6",
    x"A9",x"00",x"8D",x"51",x"D6",x"A9",x"00",x"8D",x"52",x"D6",x"A9",x"01",x"8D",x"53",x"D6",x"A0",
    x"08",x"A2",x"00",x"AD",x"53",x"D6",x"F0",x"06",x"CA",x"D0",x"F8",x"88",x"D0",x"F3",x"AD",x"53",
    x"D6",x"8D",x"04",x"06",x"AD",x"54",x"D6",x"8D",x"05",x"06",x"A9",x"00",x"8D",x"54",x"D6",x"AD",
    x"54",x"D6",x"8D",x"06",x"06",x"A9",x"00",x"8D",x"41",x"D6",x"A9",x"00",x"8D",x"42",x"D6",x"A9",
    x"00",x"8D",x"43",x"D6",x"A9",x"01",x"8D",x"40",x"D6",x"A9",x"34",x"8D",x"1A",x"D0",x"A9",x"EE",
    x"8D",x"07",x"06",x"4C",x"C3",x"E0");
	constant data : mem_t := (
    x"62",x"88",x"C7",x"00",x"01",x"00",x"00",x"00",x"11",x"FF",x"00",x"00",x"00",x"00",x"00",x"00",
    x"00",x"00",x"00",x"00",x"00",x"00",x"00",x"00",x"00",x"00",x"00",x"00",x"00",x"00",x"00",x"00",
    x"00",x"00",x"00",x"00",x"00",x"00",x"00",x"01",x"00",x"00",x"00",x"01",x"FF",x"01",x"00",x"00",
    x"07",x"00",x"00",x"00",x"00");
	-- $E140, with menu: collision mask $FF, palette 0 black, XDL and XCOLOR on, collisions cleared, MEMAC A for the 6502
	-- and ANTIC with VRAM $0000-$7FFF at $0000. Then INC $4000 for ever
	constant code2 : mem_t := (
    x"A9",x"FF",x"8D",x"49",x"D6",x"A9",x"00",x"8D",x"44",x"D6",x"8D",x"45",x"D6",x"AA",x"8D",x"46",
    x"D6",x"8D",x"47",x"D6",x"8D",x"48",x"D6",x"E8",x"D0",x"F4",x"A9",x"03",x"8D",x"40",x"D6",x"8D",
    x"4A",x"D6",x"A9",x"0F",x"8D",x"5E",x"D6",x"A9",x"80",x"8D",x"5F",x"D6",x"EE",x"00",x"40",x"4C",
    x"6C",x"E1");
	signal sdram_request, sdram_complete, sdram_write : std_logic := '0';
	signal sdram_addr : std_logic_vector(22 downto 0);
	signal sdram_do : std_logic_vector(31 downto 0) := (others=>'0');
	signal ram_request, ram_complete, ram_write : std_logic := '0';
	signal ram_addr : std_logic_vector(18 downto 0);
	signal ram_do : std_logic_vector(15 downto 0) := (others=>'0');
	signal rom_request, rom_complete : std_logic := '0';
	signal rom_addr : std_logic_vector(21 downto 0);
	signal rom_do : std_logic_vector(7 downto 0) := (others=>'0');
	signal write_data : std_logic_vector(31 downto 0);
	signal vram_request, vram_complete, vram_write : std_logic := '0';
	signal vram_addr : std_logic_vector(18 downto 0);
	signal vram_data, vram_q : std_logic_vector(7 downto 0) := (others=>'0');
	signal memac_request, memac_complete, memac_write : std_logic := '0';
	signal memac_addr : std_logic_vector(18 downto 0);
	signal memac_data, memac_q : std_logic_vector(7 downto 0) := (others=>'0');
	signal blitter_request, blitter_complete, blitter_write : std_logic := '0';
	signal blitter_addr : std_logic_vector(18 downto 0);
	signal blitter_data, blitter_q : std_logic_vector(7 downto 0) := (others=>'0');
	signal dma_fetch, dma_read, dma_ready, dma_done_reg : std_logic := '0';
	signal dma_addr24 : std_logic_vector(23 downto 0);
	signal dma_data32, snoop_data : std_logic_vector(31 downto 0);
begin
	core : entity work.atari800core
	generic map (cycle_length=>cycle_length, palette=>palette, stereo=>0, enable_vbxe=>enable_vbxe, vbxe_split_memory=>split)
	port map (
		CLK=>clk, RESET_N=>reset_n,
		VIDEO_VS=>vs, VIDEO_HS=>hs, VIDEO_R=>r, VIDEO_G=>g, VIDEO_B=>b, VIDEO_BLANK=>blank,
		SIO_AUDIO=>x"00", CA1_IN=>'1', CB1_IN=>'1', CA2_IN=>'1', CB2_IN=>'1', PORTA_IN=>x"FF", PORTB_IN=>x"FF",
		KEYBOARD_RESPONSE=>"11", POT_IN=>x"00",
		PBI_WRITE_DATA=>write_data, PBI_ROM_DO=>x"FF", PBI_TAKEOVER=>'0', PBI_REQUEST_COMPLETE=>'1', PBI_DISABLE=>'1',
		CART_RD5=>'0', PBI_MPD_N=>'1', SIO_RXD=>'1',
		CONSOL_OPTION=>'0', CONSOL_SELECT=>'0', CONSOL_START=>'0', GTIA_TRIG=>"1111", ANTIC_LIGHTPEN=>'1',
		SDRAM_REQUEST=>sdram_request, SDRAM_REQUEST_COMPLETE=>sdram_complete, SDRAM_WRITE_ENABLE=>sdram_write, SDRAM_ADDR=>sdram_addr, SDRAM_DO=>sdram_do,
		RAM_ADDR=>ram_addr, RAM_DO=>ram_do, RAM_REQUEST=>ram_request, RAM_REQUEST_COMPLETE=>ram_complete, RAM_WRITE_ENABLE=>ram_write,
		ROM_ADDR=>rom_addr, ROM_DO=>rom_do, ROM_REQUEST=>rom_request, ROM_REQUEST_COMPLETE=>rom_complete,
		DMA_FETCH=>dma_fetch, DMA_READ_ENABLE=>dma_read, DMA_32BIT_WRITE_ENABLE=>'0', DMA_16BIT_WRITE_ENABLE=>'0', DMA_8BIT_WRITE_ENABLE=>'1',
		DMA_ADDR=>dma_addr24, DMA_WRITE_DATA=>dma_data32, MEMORY_READY_DMA=>dma_ready, PBI_SNOOP_DATA=>snoop_data,
		VBXE_SWITCH=>vbxe_switch,
		vbxe_vram_addr=>vram_addr, vbxe_vram_data=>vram_data, vbxe_vram_data_in=>vram_q, vbxe_vram_request=>vram_request,
		vbxe_vram_wr_en=>vram_write, vbxe_vram_request_complete=>vram_complete,
		vbxe_memac_addr=>memac_addr, vbxe_memac_data=>memac_data, vbxe_memac_data_in=>memac_q, vbxe_memac_request=>memac_request,
		vbxe_memac_wr_en=>memac_write, vbxe_memac_request_complete=>memac_complete,
		vbxe_blitter_addr=>blitter_addr, vbxe_blitter_data=>blitter_data, vbxe_blitter_data_in=>blitter_q, vbxe_blitter_request=>blitter_request,
		vbxe_blitter_wr_en=>blitter_write, vbxe_blitter_request_complete=>blitter_complete,
		RAM_SELECT=>"000", CART_EMULATION_SELECT=>"000000", PAL=>'0', ROM_IN_RAM=>'0', THROTTLE_COUNT_6502=>std_logic_vector(to_unsigned(turbo,6)), HALT=>halt,
		TURBO_VBLANK_ONLY=>'0', freezer_enable=>'0', freezer_activate=>'0', ATARI800MODE=>'0'
	);

	dma_fetch <= dma_start and not(dma_done_reg);
	dma_read <= not(dma_write);
	dma_addr24 <= x"00" & dma_addr;
	dma_data32 <= x"000000" & dma_data;
	dma_done <= dma_done_reg;
	process(clk)
	begin
		if rising_edge(clk) then
			if dma_start='0' then
				dma_done_reg <= '0';
			elsif dma_fetch='1' and dma_ready='1' then
				dma_done_reg <= '1';
				dma_q <= snoop_data(7 downto 0);
			end if;
		end if;
	end process;

	-- memories: one clock, but 1 to 7 for MEMAC with split
	process(clk)
		variable ram : mem_t(0 to 65535) := (others=>x"00");
		variable vram : mem_t(0 to 524287) := (others=>x"00");
		variable a : integer;
		variable wait_memac, latency : integer := 0;
		variable counter : integer := -1;
		procedure vram_write_seen(a : integer; d : std_logic_vector(7 downto 0)) is
		begin
			if a=16#5000# then vram_5000 <= d; end if;
			if menu and a=16#4000# then -- the 6502 writes the old value, then the new one
				if counter<0 then counter := 0; end if;
				if to_integer(unsigned(d))=(counter+1) mod 256 then counter := counter+1;
				elsif to_integer(unsigned(d))/=counter mod 256 then bad <= bad+1; end if;
				count <= counter;
			elsif menu and counter>0 then
				bad <= bad+1;
			end if;
		end procedure;
	begin
		if rising_edge(clk) then
			sdram_complete <= sdram_request;
			ram_complete <= ram_request;
			rom_complete <= rom_request;
			vram_complete <= vram_request;
			if sdram_request='1' then
				a := to_integer(unsigned(sdram_addr(15 downto 0)));
				sdram_do(7 downto 0) <= ram(a);
				if sdram_write='1' then ram(a) := write_data(7 downto 0); end if;
				if sdram_write='1' and a/8=16#C0# then results((a mod 8)*8+7 downto (a mod 8)*8) <= write_data(7 downto 0); end if;
			end if;
			if ram_request='1' then
				a := to_integer(unsigned(ram_addr(15 downto 0)));
				ram_do(7 downto 0) <= ram(a);
				if ram_write='1' then ram(a) := write_data(7 downto 0); end if;
				if ram_write='1' and a/8=16#C0# then results((a mod 8)*8+7 downto (a mod 8)*8) <= write_data(7 downto 0); end if;
			end if;
			if rom_request='1' then
				a := to_integer(unsigned(rom_addr(13 downto 0)))-16#2000#; -- $E000
				rom_do <= x"00";
				if a>=0 and a<code'length then rom_do <= code(a); end if;
				if a>=256 and a<256+data'length then rom_do <= data(a-256); end if;
				if menu then
					if a=16#C4# then rom_do <= x"40"; end if; -- JMP $E140
					if a=16#C5# then rom_do <= x"E1"; end if;
					if a>=16#140# and a<16#140#+code2'length then rom_do <= code2(a-16#140#); end if;
				end if;
				if a=16#1FFD# then rom_do <= x"E0"; end if; -- reset vector $E000
			end if;
			if vram_request='1' then
				a := to_integer(unsigned(vram_addr));
				vram_q <= vram(a);
				if vram_write='1' then vram(a) := vram_data; vram_write_seen(a,vram_data); end if;
			end if;
			blitter_complete <= blitter_request;
			if blitter_request='1' then
				a := to_integer(unsigned(blitter_addr));
				blitter_q <= vram(a);
				if blitter_write='1' then vram(a) := blitter_data; vram_write_seen(a,blitter_data); end if;
			end if;
			memac_complete <= '0';
			if memac_request='1' and memac_complete='0' then
				if wait_memac<latency then
					wait_memac := wait_memac+1;
				else
					wait_memac := 0;
					latency := (latency*5+3) mod 7;
					memac_complete <= '1';
					a := to_integer(unsigned(memac_addr));
					memac_q <= vram(a);
					if memac_write='1' then vram(a) := memac_data; vram_write_seen(a,memac_data); end if;
				end if;
			end if;
			-- nothing but DMA may write to the RAM under MEMAC's window once the counting has started
			if menu and enable_vbxe=1 and counter>0 and dma_fetch='0' and ((ram_request and ram_write) or (sdram_request and sdram_write))='1' then
				bad <= bad+1;
			end if;
		end if;
	end process;
end sim;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_vbxe is
	generic (sw : integer := 1; cycle_length : integer := 16);
end tb_vbxe;

architecture sim of tb_vbxe is
	signal clk, reset_n, vbxe_switch : std_logic := '0';
	signal ra, ga, ba, rb, gb, bb, va, vb : std_logic_vector(7 downto 0);
	signal vsa, hsa, bla, vsb, hsb, blb : std_logic;
	signal resa, resb : std_logic_vector(63 downto 0);
begin
	clk <= not clk after 5 ns;
	vbxe_switch <= '1' when sw=1 else '0';

	a : entity work.tb_vbxe_system generic map (0,1,cycle_length) port map (clk,reset_n,'1',ra,ga,ba,vsa,hsa,bla,resa,va);
	b : entity work.tb_vbxe_system generic map (1,0,cycle_length) port map (clk,reset_n,vbxe_switch,rb,gb,bb,vsb,hsb,blb,resb,vb);

	process
		variable overlay, clocks, different, lit : integer := 0;
	begin
		wait for 200 ns;
		reset_n <= '1';
		while clocks < cycle_length*114*300 loop
			wait until rising_edge(clk);
			clocks := clocks+1;
			if clocks>1000 and (ra&ga&ba&vsa&hsa&bla)/=(rb&gb&bb&vsb&hsb&blb) then different := different+1; end if;
			if rb/=x"00" then lit := lit+1; end if;
			if rb=x"80" and gb=x"40" and bb=x"C0" then overlay := overlay+1; end if;
		end loop;
		report "without VBXE " & to_hstring(resa) & ", with " & to_hstring(resb) & ", clocks different " & integer'image(different) &
			", lit " & integer'image(lit) & ", overlay " & integer'image(overlay) & ", overlay lines " & integer'image(overlay/(160*cycle_length/2));
		assert resa(63 downto 56)=x"EE" and resa(31 downto 16)=x"A5A5" report "failure: core without VBXE" severity failure;
		if sw=0 then
			assert resa=resb and different=0 and overlay=0 and lit>0 report "failure: VBXE switched off changes something" severity failure;
		else
			-- cleared irq, irq, not busy, RAM, MEMAC, 1.26 or 1.27, core id
			assert resb=x"EE" & x"00" & x"01" & x"00" & x"55" & x"A5" & x"26" & x"10" report "failure: VBXE registers" severity failure;
			assert vb=x"A5" report "failure: MEMAC address" severity failure;
			assert overlay>20*160*cycle_length/2 and overlay mod (160*cycle_length/2)=0 report "failure: overlay" severity failure;
		end if;
		report "note: passed";
		finish;
	end process;
end sim;
