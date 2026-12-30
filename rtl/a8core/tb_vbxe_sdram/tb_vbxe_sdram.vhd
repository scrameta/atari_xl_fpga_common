-- The whole core with VBXE, twice side by side, running program.s:
--   a: all memory takes one clock, VBXE has one port for all of it (vbxe_split_memory=0)
--   b: all RAM, VBXE's too, is in one SDRAM, through the real controller and caches and with a model of the chip that checks
--      all its times. Another port reads a word every sample_period clocks, as PokeyMAX's sample engine does
-- At normal speed (turbo=1) the picture must be the same at every clock, so no cycle of the 6502, ANTIC or the overlay may
-- come late. At all speeds the 6502's results and all that is written to VBXE's memory must be the same.
package tb_vbxe_pkg is
	type slow_t is record
		ram, memac, overlay, font, map_or_xdl, blitter : natural;
	end record;
end package;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.sdram_pkg.all;
use work.tb_vbxe_pkg.all;

entity tb_vbxe_system is
	generic (sdram : integer; sample_period : positive; trace : boolean;
		samples : integer := 0;                                -- 1: PokeyMAX's sample engine is on the port instead, only with sdram=1
		program : string := "program.bin");
	port (
		clk, clk_sdram, reset_n : in std_logic;
		speed : in std_logic_vector(5 downto 0);
		ready : out std_logic;                                 -- the SDRAM is
		video : out std_logic_vector(26 downto 0);
		results : out std_logic_vector(63 downto 0) := (others=>'0');
		stop : in boolean;                                     -- then the checksum is made
		checksum : out std_logic_vector(31 downto 0) := (others=>'0');
		blits : out natural := 0;                              -- bytes written by the blitter
		slow : out slow_t := (others=>0)                       -- the slowest access, in clocks
	);
end tb_vbxe_system;

architecture sim of tb_vbxe_system is
	type mem_t is array(natural range <>) of std_logic_vector(7 downto 0);
	impure function rom_file return mem_t is
		type file_t is file of character;
		file f : file_t open read_mode is program;
		variable c : character;
		variable m : mem_t(0 to 16383);
	begin
		for i in m'range loop read(f,c); m(i) := std_logic_vector(to_unsigned(character'pos(c),8)); end loop;
		return m;
	end;
	constant rom : mem_t(0 to 16383) := rom_file;

	signal sdram_request, sdram_complete, sdram_write : std_logic := '0';
	signal sdram_addr : std_logic_vector(22 downto 0);
	signal ram_request, ram_complete, ram_write : std_logic := '0';
	signal ram_addr : std_logic_vector(18 downto 0);
	signal mem_request, mem_complete, mem_write, mem_read : std_logic := '0';
	signal mem_addr : std_logic_vector(22 downto 0);
	signal mem_do : std_logic_vector(31 downto 0) := (others=>'0');
	signal width_8, width_16, width_32, refresh : std_logic;
	signal rom_request, rom_complete : std_logic := '0';
	signal rom_addr : std_logic_vector(21 downto 0);
	signal rom_do : std_logic_vector(7 downto 0) := (others=>'0');
	signal write_data : std_logic_vector(31 downto 0);

	signal vram_request, vram_complete, vram_write : std_logic := '0';
	signal vram_addr, overlay_next, xdl_next, map_next, memac_addr, blitter_addr : std_logic_vector(18 downto 0);
	signal vram_data, vram_q, memac_data, memac_q, blitter_data, blitter_q : std_logic_vector(7 downto 0) := (others=>'0');
	signal ideal_q : std_logic_vector(7 downto 0) := (others=>'0');
	signal vram_stream : std_logic_vector(1 downto 0);
	signal read_ahead, drop : std_logic_vector(2 downto 0);
	signal memac_request, memac_write, memac_complete, blitter_request, blitter_write, blitter_complete : std_logic := '0';
	signal sample_request, sample_write, sample_ready : std_logic := '0';
	signal sample_addr : std_logic_vector(15 downto 0);
	signal sample_data, sample_q : std_logic_vector(7 downto 0) := (others=>'0');
	signal r, g, b : std_logic_vector(7 downto 0);
	signal vs, hs, blank : std_logic;
begin
	video <= vs&hs&blank&r&g&b;

	core : entity work.atari800core
	generic map (cycle_length=>32, stereo=>0, enable_vbxe=>1, vbxe_split_memory=>sdram, sample=>samples, sample_ram_port=>samples)
	port map (
		CLK=>clk, RESET_N=>reset_n,
		VIDEO_VS=>vs, VIDEO_HS=>hs, VIDEO_R=>r, VIDEO_G=>g, VIDEO_B=>b, VIDEO_BLANK=>blank,
		SIO_AUDIO=>x"00", CA1_IN=>'1', CB1_IN=>'1', CA2_IN=>'1', CB2_IN=>'1', PORTA_IN=>x"FF", PORTB_IN=>x"FF",
		KEYBOARD_RESPONSE=>"11", POT_IN=>x"00", ANTIC_REFRESH=>refresh,
		PBI_WRITE_DATA=>write_data, PBI_ROM_DO=>x"FF", PBI_TAKEOVER=>'0', PBI_REQUEST_COMPLETE=>'1', PBI_DISABLE=>'1',
		PBI_WIDTH_8bit_ACCESS=>width_8, PBI_WIDTH_16bit_ACCESS=>width_16, PBI_WIDTH_32bit_ACCESS=>width_32,
		CART_RD5=>'0', PBI_MPD_N=>'1', SIO_RXD=>'1',
		CONSOL_OPTION=>'0', CONSOL_SELECT=>'0', CONSOL_START=>'0', GTIA_TRIG=>"1111", ANTIC_LIGHTPEN=>'1',
		SDRAM_REQUEST=>sdram_request, SDRAM_REQUEST_COMPLETE=>sdram_complete, SDRAM_WRITE_ENABLE=>sdram_write, SDRAM_ADDR=>sdram_addr, SDRAM_DO=>mem_do,
		RAM_ADDR=>ram_addr, RAM_DO=>mem_do(15 downto 0), RAM_REQUEST=>ram_request, RAM_REQUEST_COMPLETE=>ram_complete, RAM_WRITE_ENABLE=>ram_write,
		ROM_ADDR=>rom_addr, ROM_DO=>rom_do, ROM_REQUEST=>rom_request, ROM_REQUEST_COMPLETE=>rom_complete,
		DMA_FETCH=>'0', DMA_READ_ENABLE=>'0', DMA_32BIT_WRITE_ENABLE=>'0', DMA_16BIT_WRITE_ENABLE=>'0', DMA_8BIT_WRITE_ENABLE=>'0',
		DMA_ADDR=>x"000000", DMA_WRITE_DATA=>x"00000000",
		VBXE_SWITCH=>'1',
		vbxe_vram_addr=>vram_addr, vbxe_vram_data=>vram_data, vbxe_vram_data_in=>vram_q, vbxe_vram_request=>vram_request,
		vbxe_vram_wr_en=>vram_write, vbxe_vram_request_complete=>vram_complete,
		vbxe_vram_stream=>vram_stream, vbxe_overlay_next=>overlay_next, vbxe_xdl_next=>xdl_next, vbxe_map_next=>map_next,
		vbxe_read_ahead=>read_ahead, vbxe_drop=>drop,
		vbxe_memac_addr=>memac_addr, vbxe_memac_data=>memac_data, vbxe_memac_data_in=>memac_q, vbxe_memac_request=>memac_request,
		vbxe_memac_wr_en=>memac_write, vbxe_memac_request_complete=>memac_complete,
		vbxe_blitter_addr=>blitter_addr, vbxe_blitter_data=>blitter_data, vbxe_blitter_data_in=>blitter_q, vbxe_blitter_request=>blitter_request,
		vbxe_blitter_wr_en=>blitter_write, vbxe_blitter_request_complete=>blitter_complete,
		SAMPLE_RAM_REQUEST=>sample_request, SAMPLE_RAM_ADDR=>sample_addr, SAMPLE_RAM_WRITE_ENABLE=>sample_write, SAMPLE_RAM_WRITE_DATA=>sample_data,
		SAMPLE_RAM_READY=>sample_ready, SAMPLE_RAM_READ_DATA=>sample_q,
		RAM_SELECT=>"000", CART_EMULATION_SELECT=>"000000", PAL=>'0', ROM_IN_RAM=>'0', THROTTLE_COUNT_6502=>speed, HALT=>'0',
		TURBO_VBLANK_ONLY=>'0', freezer_enable=>'0', freezer_activate=>'0', ATARI800MODE=>'0'
	);

	-- ROM, the same for both
	process(clk)
	begin
		if rising_edge(clk) then
			rom_complete <= rom_request;
			if rom_request='1' then rom_do <= rom(to_integer(unsigned(rom_addr(13 downto 0)))); end if;
		end if;
	end process;

	mem_request <= sdram_request or ram_request;
	mem_write <= sdram_write when sdram_request='1' else ram_write when ram_request='1' else sdram_write;
	mem_read <= not mem_write;
	mem_addr <= "0000"&ram_addr when ram_request='1' else sdram_addr;

	process(clk)
	begin
		if rising_edge(clk) then
			if mem_request='1' and mem_write='1' and unsigned(mem_addr(15 downto 3))=16#C0# then
				results(to_integer(unsigned(mem_addr(2 downto 0)))*8+7 downto to_integer(unsigned(mem_addr(2 downto 0)))*8) <= write_data(7 downto 0);
			end if;
		end if;
	end process;

	-- how long everything waits. The first clock is the one after the request
	process(clk)
		variable ram_n, memac_n, display_n, blitter_n : natural := 0;
		variable display : std_logic_vector(1 downto 0);
		variable s : slow_t := (others=>0);
		variable ram_waits, blitter_waits : boolean := false;
	begin
		if rising_edge(clk) and reset_n='1' then
			ram_n := ram_n+1; memac_n := memac_n+1; display_n := display_n+1; blitter_n := blitter_n+1;
			if mem_complete='1' and mem_request='0' and ram_waits then s.ram := maximum(s.ram,ram_n); ram_waits := false; end if;
			if vram_complete='1' then
				case display is
					when "00" => s.overlay := maximum(s.overlay,display_n);
					when "11" => s.font := maximum(s.font,display_n);
					when others => s.map_or_xdl := maximum(s.map_or_xdl,display_n);
				end case;
			end if;
			if memac_request='1' and memac_complete='1' then s.memac := maximum(s.memac,memac_n); end if;
			if blitter_complete='1' and blitter_request='0' and blitter_waits then s.blitter := maximum(s.blitter,blitter_n); blitter_waits := false; end if;
			if mem_request='1' then ram_n := 0; ram_waits := mem_complete='0'; end if;
			if vram_request='1' then display_n := 0; display := vram_stream; end if;
			if memac_request='0' then memac_n := 0; end if;
			if blitter_request='1' then blitter_n := 0; blitter_waits := blitter_complete='0'; end if;
			slow <= s;
		end if;
	end process;

	-- everything that happens to VBXE's memory, to look for the first difference: writes, and the reads for the picture
	log : if trace generate
		process(clk)
			file f : text open write_mode is "trace." & integer'image(sdram);
			variable l : line;
			procedure put(what : string; a : std_logic_vector; d : std_logic_vector) is
			begin
				write(l,what & " " & to_hstring(a) & " " & to_hstring(d) & " " & integer'image(now/1 us)); writeline(f,l);
			end;
		begin
			if rising_edge(clk) then
				if vram_request='1' and vram_write='1' then put("w",vram_addr,vram_data); end if;
				if vram_request='1' and vram_write='0' and sdram=1 then put("d" & integer'image(to_integer(unsigned(vram_stream))),vram_addr,x"00"); end if;
				if memac_request='1' and memac_write='1' and memac_complete='1' then put("w",memac_addr,memac_data); end if;
				if blitter_request='1' and blitter_write='1' then put("w",blitter_addr,blitter_data); end if;
			end if;
		end process;
	end generate;

	-- what VBXE's memory should have at the end
	process(clk)
		variable vram : mem_t(0 to 524287) := (others=>x"00");
		variable s : unsigned(31 downto 0) := (others=>'0');
		variable done : boolean := false;
	begin
		if rising_edge(clk) then
			if vram_request='1' then
				ideal_q <= vram(to_integer(unsigned(vram_addr)));
				if vram_write='1' then
					assert sdram=0 report "failure: a write by the display" severity failure;
					vram(to_integer(unsigned(vram_addr))) := vram_data;
				end if;
			end if;
			if memac_request='1' and memac_write='1' then vram(to_integer(unsigned(memac_addr))) := memac_data; end if;
			if blitter_request='1' and blitter_write='1' then
				vram(to_integer(unsigned(blitter_addr))) := blitter_data;
				blits <= blits+1;
			end if;
			if stop and not done then
				done := true;
				for i in vram'range loop s := (s(30 downto 0)&s(31)) + unsigned(vram(i)); end loop;
				checksum <= std_logic_vector(s);
			end if;
		end if;
	end process;

	ideal : if sdram=0 generate
		process(clk)
			variable ram : mem_t(0 to 65535) := (others=>x"00");
			variable a : integer;
		begin
			if rising_edge(clk) then
				mem_complete <= mem_request;
				vram_complete <= vram_request;
				if mem_request='1' then
					a := to_integer(unsigned(mem_addr(15 downto 0)));
					mem_do(7 downto 0) <= ram(a);
					if mem_write='1' then ram(a) := write_data(7 downto 0); end if;
				end if;
			end if;
		end process;
		vram_q <= ideal_q;
		sdram_complete <= mem_complete;
		ram_complete <= mem_complete;
		ready <= '1';
	end generate;

	real_sdram : if sdram=1 generate
		constant out_delay : time := 3 ns;
		signal cache_req, memac_req : sdram_request_t;
		signal cache_rsp, memac_rsp : sdram_response_t;
		signal req : sdram_request_array(0 to 3) := (others=>sdram_request_none);
		signal rsp : sdram_response_array(0 to 3);
		signal dram_clk, sdram_reset_n : std_logic := '0';
		signal c_addr, m_addr : std_logic_vector(12 downto 0);
		signal c_ctl, m_ctl : std_logic_vector(8 downto 0) := (others=>'0');
		signal dq : std_logic_vector(15 downto 0);
		signal q : std_logic_vector(7 downto 0);
	begin
		dram_clk <= transport not clk_sdram after out_delay;
		m_ctl <= transport c_ctl after out_delay;
		m_addr <= transport c_addr after out_delay;
		sdram_reset_n <= '1' after 50 ns;
		sdram_complete <= mem_complete;
		ram_complete <= mem_complete;

		cache : entity work.sdram_cache
		port map (CLK=>clk, RESET_N=>sdram_reset_n, DATA_IN=>write_data, ADDRESS_IN=>mem_addr,
			READ_EN=>mem_read, WRITE_EN=>mem_write, REQUEST=>mem_request,
			BYTE_ACCESS=>width_8, WORD_ACCESS=>width_16, LONGWORD_ACCESS=>width_32,
			COMPLETE=>mem_complete, DATA_OUT=>mem_do, REQ=>cache_req, RSP=>cache_rsp);

		vbxe : entity work.vbxe_sdram
		port map (CLK=>clk, RESET_N=>sdram_reset_n,
			DISPLAY_REQUEST=>vram_request, DISPLAY_STREAM=>vram_stream, DISPLAY_ADDR=>vram_addr, DISPLAY_COMPLETE=>vram_complete, DISPLAY_DATA=>q,
			OVERLAY_NEXT=>overlay_next, XDL_NEXT=>xdl_next, MAP_NEXT=>map_next, READ_AHEAD=>read_ahead, DROP=>drop,
			MEMAC_REQUEST=>memac_request, MEMAC_WRITE_ENABLE=>memac_write, MEMAC_ADDR=>memac_addr, MEMAC_WRITE_DATA=>memac_data,
			MEMAC_COMPLETE=>memac_complete, MEMAC_READ_DATA=>memac_q,
			BLITTER_REQUEST=>blitter_request, BLITTER_WRITE_ENABLE=>blitter_write, BLITTER_ADDR=>blitter_addr, BLITTER_WRITE_DATA=>blitter_data,
			BLITTER_COMPLETE=>blitter_complete, BLITTER_READ_DATA=>blitter_q,
			DISPLAY_REQ=>req(1), DISPLAY_RSP=>rsp(1), MEMAC_REQ=>memac_req, MEMAC_RSP=>memac_rsp, BLITTER_REQ=>req(3), BLITTER_RSP=>rsp(3));
		vram_q <= q;

		share : entity work.sdram_share
		port map (CLK=>clk, RESET_N=>sdram_reset_n, A_REQ=>cache_req, A_RSP=>cache_rsp, B_REQ=>memac_req, B_RSP=>memac_rsp, REQ=>req(0), RSP=>rsp(0));

		controller : entity work.sdram_multiport
		generic map (ports=>4, fast_command=>0, t_powerup_us=>2, max_wait=>(32,32,64,255))
		port map (CLK_SYSTEM=>clk, CLK_SDRAM=>clk_sdram, RESET_N=>sdram_reset_n, REQ=>req, RSP=>rsp, REFRESH=>refresh, READY=>ready,
			SDRAM_ADDR=>c_addr, SDRAM_DQ=>dq, SDRAM_BA0=>c_ctl(0), SDRAM_BA1=>c_ctl(1), SDRAM_CKE=>c_ctl(2),
			SDRAM_CS_N=>c_ctl(3), SDRAM_RAS_N=>c_ctl(4), SDRAM_CAS_N=>c_ctl(5), SDRAM_WE_N=>c_ctl(6),
			SDRAM_ldqm=>c_ctl(7), SDRAM_udqm=>c_ctl(8));

		chip : entity work.sdram_model
		generic map (unwritten=>0, check_init=>false)
		port map (clk=>dram_clk, cke=>m_ctl(2), cs_n=>m_ctl(3), ras_n=>m_ctl(4), cas_n=>m_ctl(5), we_n=>m_ctl(6),
			ldqm=>m_ctl(7), udqm=>m_ctl(8), ba=>m_ctl(1 downto 0), addr=>m_addr, dq=>dq);

		reader : if samples=0 generate
			-- the samples: another row each time
			process(clk)
				variable n, row : natural := 0;
			begin
				if rising_edge(clk) then
					if rsp(2).ready='1' then req(2).valid <= '0'; end if;
					n := n+1;
					if n>=sample_period and sdram_reset_n='1' then
						n := 0;
						row := (row+1) mod 64;
						req(2).valid <= '1';
						req(2).addr <= "01"&std_logic_vector(to_unsigned(row,13))&x"00";
					end if;
				end if;
			end process;
		end generate;
		engine : if samples=1 generate
			port1 : entity work.sdram_byte_port
			generic map (address_width=>16, base=>"01"&"000"&x"00000")
			port map (CLK=>clk, RESET_N=>sdram_reset_n, REQUEST=>sample_request, WRITE_ENABLE=>sample_write, ADDR=>sample_addr,
				WRITE_DATA=>sample_data, READY=>sample_ready, READ_DATA=>sample_q, REQ=>req(2), RSP=>rsp(2));
		end generate;
	end generate;
end sim;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.tb_vbxe_pkg.all;

entity tb_vbxe_sdram is
	generic (turbo : positive := 1; sample_period : positive := 32; trace : boolean := false);
end tb_vbxe_sdram;

architecture sim of tb_vbxe_sdram is
	signal clk, clk_sdram, reset_n : std_logic := '0';
	signal speed : std_logic_vector(5 downto 0);
	signal ready_a, ready_b : std_logic;
	signal va, vb : std_logic_vector(26 downto 0);
	signal ra, rb : std_logic_vector(63 downto 0);
	signal sa, sb : std_logic_vector(31 downto 0);
	signal blits_a, blits_b : natural;
	signal stop : boolean := false;
	signal lines_different : natural := 0;
	signal slow_a, slow_b : slow_t;
begin
	speed <= std_logic_vector(to_unsigned(turbo,6));

	process
	begin
		wait for 4.348 ns; clk_sdram <= '1'; clk <= not clk;
		wait for 4.348 ns; clk_sdram <= '0';
	end process;

	a : entity work.tb_vbxe_system generic map (0,sample_period,trace) port map (clk,clk_sdram,reset_n,speed,ready_a,va,ra,stop,sa,blits_a,slow_a);
	b : entity work.tb_vbxe_system generic map (1,sample_period,trace) port map (clk,clk_sdram,reset_n,speed,ready_b,vb,rb,stop,sb,blits_b,slow_b);

	-- the picture, line by line
	process(clk)
		variable different : boolean := false;
		variable line, frame : natural := 0;
		variable hs, vs : std_logic := '0';
	begin
		if rising_edge(clk) and reset_n='1' and not stop then
			if va/=vb and not different then
				different := true;
				if turbo=1 and lines_different<20 then
					report "frame " & integer'image(frame) & " line " & integer'image(line) & ": the picture is different, " & to_hstring(va) & " and " & to_hstring(vb);
				end if;
			end if;
			if va(25)='1' and hs='0' then
				line := line+1;
				if different then lines_different <= lines_different+1; end if;
				different := false;
			end if;
			if va(26)='1' and vs='0' then line := 0; frame := frame+1; report "frame " & integer'image(frame); end if;
			hs := va(25); vs := va(26);
		end if;
	end process;

	process
	begin
		wait until rising_edge(clk) and ready_a='1' and ready_b='1';
		for i in 1 to 600 loop wait until rising_edge(clk); end loop; -- the caches clear their tags
		reset_n <= '1';
		wait until rising_edge(clk) and ra(63 downto 56)=x"EE" and rb(63 downto 56)=x"EE" for 200 ms;
		assert ra(63 downto 56)=x"EE" and rb(63 downto 56)=x"EE" report "failure: the program doesn't end" severity failure;
		stop <= true;
		for i in 1 to 4 loop wait until rising_edge(clk); end loop;
		report "results " & to_hstring(ra) & " and " & to_hstring(rb) & ", memory " & to_hstring(sa) & " and " & to_hstring(sb);
		report "the slowest in the SDRAM, in clocks of the 32 in a cycle: 6502 and ANTIC " & integer'image(slow_b.ram) & ", MEMAC " & integer'image(slow_b.memac)
			& ", overlay " & integer'image(slow_b.overlay) & ", font " & integer'image(slow_b.font) & ", map and XDL " & integer'image(slow_b.map_or_xdl)
			& ", blitter " & integer'image(slow_b.blitter);
		report integer'image(lines_different) & " lines of the picture are different";
		assert turbo>1 or lines_different=0 report "failure: the picture" severity failure;
		assert ra=rb and rb(47 downto 40)=x"00" and rb(31 downto 24)=x"00" report "failure: the results, or the blitter isn't ready" severity failure;
		assert sa=sb report "failure: what was written to VBXE's memory" severity failure;
		report "note: passed";
		finish;
	end process;
end sim;
