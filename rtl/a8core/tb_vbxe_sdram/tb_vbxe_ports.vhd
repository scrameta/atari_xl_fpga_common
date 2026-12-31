-- vbxe_sdram alone, with the real controller and the model of the chip: random traffic of the display, MEMAC, the blitter and
-- the Atari, much more than VBXE makes. Each byte read is checked. A few seconds, where tb_vbxe_sdram takes most of an hour.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.env.all;
use work.sdram_pkg.all;

entity tb_vbxe_ports is
end tb_vbxe_ports;

architecture sim of tb_vbxe_ports is
	constant out_delay : time := 3 ns;
	constant rounds : natural := 40;
	type mem_t is array(natural range <>) of std_logic_vector(7 downto 0);
	shared variable vram : mem_t(0 to 524287) := (others=>x"00");

	signal clk, clk_sdram, reset_n, ready : std_logic := '0';
	signal display_request, display_complete : std_logic := '0';
	signal display_stream : std_logic_vector(1 downto 0) := "00";
	signal display_addr : std_logic_vector(18 downto 0) := (others=>'0');
	signal display_data : std_logic_vector(7 downto 0);
	type streams_t is array(0 to 2) of std_logic_vector(18 downto 0);
	signal stream_next : streams_t := (others=>(others=>'0'));
	signal read_ahead, drop : std_logic_vector(2 downto 0) := "000";
	signal memac_request, memac_write, memac_complete, blitter_request, blitter_write, blitter_complete : std_logic := '0';
	signal memac_addr, blitter_addr : std_logic_vector(18 downto 0) := (others=>'0');
	signal memac_data, memac_q, blitter_data, blitter_q : std_logic_vector(7 downto 0) := (others=>'0');
	signal atari_req, memac_req : sdram_request_t := sdram_request_none;
	signal atari_rsp, memac_rsp : sdram_response_t;
	signal req : sdram_request_array(0 to 3) := (others=>sdram_request_none);
	signal rsp : sdram_response_array(0 to 3);
	signal c_addr, m_addr : std_logic_vector(12 downto 0);
	signal c_ctl, m_ctl : std_logic_vector(8 downto 0) := (others=>'0');
	signal dq : std_logic_vector(15 downto 0);
	signal dram_clk : std_logic := '0';

	signal phase : natural := 0;                          -- odd: write, even: read what the other has written
	signal memac_phase, blitter_phase : natural := 0;     -- that they are ready with
	signal display_reads : natural := 0;
	signal display_on : std_logic := '0';
begin
	process
	begin
		wait for 4.348 ns; clk_sdram <= '1'; clk <= not clk;
		wait for 4.348 ns; clk_sdram <= '0';
	end process;
	reset_n <= '1' after 50 ns;
	dram_clk <= transport not clk_sdram after out_delay;
	m_ctl <= transport c_ctl after out_delay;
	m_addr <= transport c_addr after out_delay;

	vbxe : entity work.vbxe_sdram
	port map (CLK=>clk, RESET_N=>reset_n,
		DISPLAY_REQUEST=>display_request, DISPLAY_STREAM=>display_stream, DISPLAY_ADDR=>display_addr, DISPLAY_COMPLETE=>display_complete, DISPLAY_DATA=>display_data,
		OVERLAY_NEXT=>stream_next(0), XDL_NEXT=>stream_next(1), MAP_NEXT=>stream_next(2), READ_AHEAD=>read_ahead, DROP=>drop,
		MEMAC_REQUEST=>memac_request, MEMAC_WRITE_ENABLE=>memac_write, MEMAC_ADDR=>memac_addr, MEMAC_WRITE_DATA=>memac_data,
		MEMAC_COMPLETE=>memac_complete, MEMAC_READ_DATA=>memac_q,
		BLITTER_REQUEST=>blitter_request, BLITTER_WRITE_ENABLE=>blitter_write, BLITTER_ADDR=>blitter_addr, BLITTER_WRITE_DATA=>blitter_data,
		BLITTER_COMPLETE=>blitter_complete, BLITTER_READ_DATA=>blitter_q,
		DISPLAY_REQ=>req(1), DISPLAY_RSP=>rsp(1), MEMAC_REQ=>memac_req, MEMAC_RSP=>memac_rsp, BLITTER_REQ=>req(3), BLITTER_RSP=>rsp(3));

	share : entity work.sdram_share
	port map (CLK=>clk, RESET_N=>reset_n, A_REQ=>atari_req, A_RSP=>atari_rsp, B_REQ=>memac_req, B_RSP=>memac_rsp, REQ=>req(0), RSP=>rsp(0));

	controller : entity work.sdram_multiport
	generic map (ports=>4, fast_command=>0, t_powerup_us=>2, max_wait=>(32,32,64,255))
	port map (CLK_SYSTEM=>clk, CLK_SDRAM=>clk_sdram, RESET_N=>reset_n, REQ=>req, RSP=>rsp, REFRESH=>'0', READY=>ready,
		SDRAM_ADDR=>c_addr, SDRAM_DQ=>dq, SDRAM_BA0=>c_ctl(0), SDRAM_BA1=>c_ctl(1), SDRAM_CKE=>c_ctl(2),
		SDRAM_CS_N=>c_ctl(3), SDRAM_RAS_N=>c_ctl(4), SDRAM_CAS_N=>c_ctl(5), SDRAM_WE_N=>c_ctl(6),
		SDRAM_ldqm=>c_ctl(7), SDRAM_udqm=>c_ctl(8));

	chip : entity work.sdram_model
	generic map (unwritten=>0, check_init=>false)
	port map (clk=>dram_clk, cke=>m_ctl(2), cs_n=>m_ctl(3), ras_n=>m_ctl(4), cas_n=>m_ctl(5), we_n=>m_ctl(6),
		ldqm=>m_ctl(7), udqm=>m_ctl(8), ba=>m_ctl(1 downto 0), addr=>m_addr, dq=>dq);

	-- the Atari's cache lines and the samples
	process
		variable s1, s2 : positive := 77;
		variable r : real;
		impure function rnd(n : positive) return natural is begin uniform(s1,s2,r); return integer(floor(r*real(n))); end;
		variable left : natural;
	begin
		wait until rising_edge(clk) and ready='1';
		loop
			atari_req.valid <= '1'; atari_req.len <= "011"; atari_req.addr <= "00000000000"&std_logic_vector(to_unsigned(rnd(1024),10))&"00";
			wait until rising_edge(clk) and atari_rsp.ready='1';
			atari_req.valid <= '0';
			left := 4;
			while left>0 loop wait until rising_edge(clk); if atari_rsp.rvalid='1' then left := left-1; end if; end loop;
			for i in 1 to rnd(40) loop wait until rising_edge(clk); end loop;
		end loop;
	end process;
	process
		variable row : natural := 0;
	begin
		wait until rising_edge(clk) and ready='1';
		loop
			row := (row+1) mod 64;
			req(2).valid <= '1'; req(2).addr <= "01"&std_logic_vector(to_unsigned(row,13))&x"00";
			wait until rising_edge(clk) and rsp(2).ready='1';
			req(2).valid <= '0';
			for i in 1 to 30 loop wait until rising_edge(clk); end loop;
		end loop;
	end process;

	process
	begin
		wait until rising_edge(clk) and ready='1';
		for i in 1 to 600 loop wait until rising_edge(clk); end loop;
		for i in 1 to 2*rounds loop
			phase <= i;
			wait until rising_edge(clk) and memac_phase=i and blitter_phase=i for 20 ms;
			assert memac_phase=i and blitter_phase=i report "failure: MEMAC or the blitter hangs" severity failure;
			for j in 1 to 100 loop wait until rising_edge(clk); end loop; -- the last writes of the blitter
			if i=1 then display_on <= '1'; end if;
		end loop;
		assert display_reads>10000 report "failure: too few reads for the display: " & integer'image(display_reads) severity failure;
		report "note: passed, with " & integer'image(display_reads) & " reads for the display";
		finish;
	end process;

	-- MEMAC writes $00000-$007FF, the blitter $01000-$017FF: the same lines of its cache. First both write $20000 and up for the display
	memac : process
		variable s1, s2 : positive := 5;
		variable r : real;
		impure function rnd(n : positive) return natural is begin uniform(s1,s2,r); return integer(floor(r*real(n))); end;
		variable a, p : natural := 0;
	begin
		wait until rising_edge(clk) and phase/=p;
		p := phase;
		for i in 0 to 999 loop
			if p mod 2=1 and rnd(4)/=0 then memac_write <= '1'; a := rnd(2048); else memac_write <= '0'; a := rnd(2048); if p mod 2=0 then a := a+4096; end if; end if;
			memac_addr <= std_logic_vector(to_unsigned(a,19));
			memac_data <= std_logic_vector(to_unsigned(rnd(256),8));
			memac_request <= '1';
			wait until rising_edge(clk) and memac_complete='1';
			if memac_write='1' then vram(a) := memac_data;
			else assert memac_q=vram(a) report "failure: MEMAC reads " & to_hstring(memac_q) & " at " & integer'image(a) & ", should be " & to_hstring(vram(a)) severity failure; end if;
			memac_request <= '0';
			for j in 0 to rnd(8) loop wait until rising_edge(clk); end loop;
		end loop;
		memac_phase <= p;
	end process;

	blitter : process
		variable s1, s2 : positive := 9;
		variable r : real;
		impure function rnd(n : positive) return natural is begin uniform(s1,s2,r); return integer(floor(r*real(n))); end;
		variable a, p, n : natural := 0;
	begin
		wait until rising_edge(clk) and phase/=p;
		p := phase;
		n := 1999; if p=1 then n := 16383; end if;
		a := 0;
		for i in 0 to n loop
			blitter_write <= '0';
			if p=1 then blitter_write <= '1'; a := 131072+i;
			elsif p mod 2=1 then
				a := 4096+(a+rnd(3)) mod 2048;
				if rnd(2)=0 then blitter_write <= '1'; end if;
			else a := (a+rnd(5)) mod 2048;
			end if;
			blitter_addr <= std_logic_vector(to_unsigned(a,19));
			blitter_data <= std_logic_vector(to_unsigned(rnd(256),8));
			blitter_request <= '1';
			wait until rising_edge(clk);
			blitter_request <= '0';
			while blitter_complete='0' loop wait until rising_edge(clk); end loop;
			if blitter_write='1' then vram(a) := blitter_data;
			else assert blitter_q=vram(a) report "failure: the blitter reads " & to_hstring(blitter_q) & " at " & integer'image(a) & ", should be " & to_hstring(vram(a)) severity failure; end if;
			for j in 1 to rnd(4) loop wait until rising_edge(clk); end loop;
		end loop;
		blitter_phase <= p;
	end process;

	-- streams that read on, sometimes jump, and are dropped each "line"; and font reads
	display : process
		variable s1, s2 : positive := 21;
		variable r : real;
		impure function rnd(n : positive) return natural is begin uniform(s1,s2,r); return integer(floor(r*real(n))); end;
		type ints is array(0 to 3) of natural;
		variable at : ints := (131072,135168,139264,143360);
		variable s : natural;
	begin
		wait until rising_edge(clk) and display_on='1';
		read_ahead <= "111";
		for i in 0 to 2 loop stream_next(i) <= std_logic_vector(to_unsigned(at(i),19)); end loop;
		loop
			for n in 1 to 200 loop
				s := rnd(6); if s>3 then s := 0; end if;
				if s=3 then at(3) := 143360+rnd(4000); end if;
				display_stream <= std_logic_vector(to_unsigned(s,2));
				display_addr <= std_logic_vector(to_unsigned(at(s),19));
				display_request <= '1';
				wait until rising_edge(clk);
				display_request <= '0';
				if s<3 then
					stream_next(s) <= std_logic_vector(to_unsigned(at(s)+1,19));
				end if;
				wait until rising_edge(clk) and display_complete='1' for 100 us;
				assert display_complete='1' report "failure: the display hangs in stream " & integer'image(s) severity failure;
				assert display_data=vram(at(s)) report "failure: the display reads " & to_hstring(display_data) & " at " & integer'image(at(s)) & " of stream " & integer'image(s) & ", should be " & to_hstring(vram(at(s))) severity failure;
				if s<3 then
					at(s) := at(s)+1;
					if rnd(100)=0 or at(s) mod 4096>4000 then at(s) := 131072+s*4096+rnd(3000); stream_next(s) <= std_logic_vector(to_unsigned(at(s),19)); end if;
				end if;
				display_reads <= display_reads+1;
				for j in 1 to rnd(12) loop wait until rising_edge(clk); end loop;
			end loop;
			drop <= std_logic_vector(to_unsigned(rnd(8),3));
			for j in 1 to 1+rnd(8) loop wait until rising_edge(clk); end loop;
			drop <= "000";
		end loop;
	end process;
end sim;
