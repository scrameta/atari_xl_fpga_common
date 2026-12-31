-- The firmware's menu while a program uses VBXE. usage: run.sh menu
-- The same two cores as in tb_vbxe, a without VBXE and b with it. b's program hides ANTIC's screen as well as it can: an overlay,
-- XCOLOR, a black palette and VBXE's memory over $0000-$7FFF, for the 6502 and ANTIC. Checked is that:
--   while HALT is 1 the menu that DMA draws gives the same picture on both, clock for clock
--   DMA then reaches the Atari's memory, and not VBXE's
--   afterwards the overlay is back, no collision was seen, and the 6502 has gone on counting in VBXE's memory
--   HALT at any time (ANTIC's screen is on) doesn't lose, repeat or misplace an access of the 6502, or stop the core
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.env.all;

entity tb_vbxe_menu is
	generic (split : integer := 1; turbo : integer := 1; cycle_length : integer := 16);
end tb_vbxe_menu;

architecture sim of tb_vbxe_menu is
	signal clk, reset_n : std_logic := '0';
	signal ra, ga, ba, rb, gb, bb : std_logic_vector(7 downto 0);
	signal vsa, hsa, bla, vsb, hsb, blb : std_logic;
	signal halt, dma_start, dma_write, done_a, done_b, compare : std_logic := '0';
	signal dma_addr : std_logic_vector(15 downto 0) := (others=>'0');
	signal dma_data, qa, qb : std_logic_vector(7 downto 0) := (others=>'0');
	signal count, bad, different, lit, overlay : integer := 0;
	type bytes_t is array(natural range <>) of std_logic_vector(7 downto 0);
	-- as in the firmware's freeze.c
	constant dl : bytes_t := (x"70",x"70",x"47",x"40",x"0C",x"70",x"42",x"68",x"0C",x"02",x"02",x"02",x"02",x"02",x"02",x"02",x"02",x"02",x"02",
		x"02",x"02",x"02",x"02",x"02",x"02",x"02",x"02",x"02",x"02",x"02",x"02",x"41",x"00",x"06");
begin
	clk <= not clk after 5 ns;

	a : entity work.tb_vbxe_system generic map (0,1,cycle_length,0,turbo,true)
		port map (clk=>clk, reset_n=>reset_n, vbxe_switch=>'1', r=>ra, g=>ga, b=>ba, vs=>vsa, hs=>hsa, blank=>bla, halt=>halt,
			dma_start=>dma_start, dma_write=>dma_write, dma_addr=>dma_addr, dma_data=>dma_data, dma_done=>done_a, dma_q=>qa);
	b : entity work.tb_vbxe_system generic map (1,0,cycle_length,split,turbo,true)
		port map (clk=>clk, reset_n=>reset_n, vbxe_switch=>'1', r=>rb, g=>gb, b=>bb, vs=>vsb, hs=>hsb, blank=>blb, halt=>halt,
			dma_start=>dma_start, dma_write=>dma_write, dma_addr=>dma_addr, dma_data=>dma_data, dma_done=>done_b, dma_q=>qb,
			count=>count, bad=>bad);

	process(clk)
	begin
		if rising_edge(clk) then
			if compare='1' and (ra&ga&ba&vsa&hsa&bla)/=(rb&gb&bb&vsb&hsb&blb) then different <= different+1; end if;
			if compare='1' and unsigned(rb)>16#20# then lit <= lit+1; end if;
			if rb=x"80" and gb=x"40" and bb=x"C0" then overlay <= overlay+1; end if;
		end if;
	end process;

	process
		variable seed1, seed2 : positive := 7;
		variable x : real;
		variable count0, overlay0, bad0 : integer;
		procedure clocks(n : integer) is
		begin
			for i in 1 to n loop wait until rising_edge(clk); end loop;
		end procedure;
		procedure dma(addr : integer; write : std_logic; d : std_logic_vector(7 downto 0) := x"00") is
		begin
			dma_addr <= std_logic_vector(to_unsigned(addr,16));
			dma_data <= d;
			dma_write <= write;
			dma_start <= '1';
			for i in 1 to 2000 loop
				wait until rising_edge(clk);
				exit when (done_a and done_b)='1';
				assert i<2000 report "failure: DMA hangs" severity failure;
			end loop;
			dma_start <= '0';
			clocks(2);
		end procedure;
		impure function random(n : integer) return integer is
		begin
			uniform(seed1,seed2,x);
			return integer(floor(x*real(n)));
		end function;
	begin
		wait for 200 ns;
		reset_n <= '1';
		for i in 1 to 300 loop
			clocks(cycle_length*114);
			exit when count>20;
		end loop;
		assert count>20 report "failure: the program doesn't run" severity failure;

		-- the menu
		halt <= '1';
		clocks(cycle_length*4);
		count0 := count;
		dma(16#D400#,'1');
		dma(16#D301#,'1',x"FF");
		for i in 0 to 31 loop dma(16#D000#+i,'1'); end loop;
		dma(16#4000#,'0');
		assert qb=x"55" report "failure: DMA reads " & to_hstring(qb) & " at $4000, not the Atari's RAM" severity failure;
		dma(16#4000#,'1',x"AA");
		dma(16#4000#,'0');
		assert qb=x"AA" report "failure: DMA write" severity failure;
		dma(16#4000#,'1',x"55");
		for i in 0 to 959 loop dma(16#0C40#+i,'1',std_logic_vector(to_unsigned(i mod 40,8))); end loop;
		for i in dl'range loop dma(16#0600#+i,'1',dl(i)); end loop;
		dma(16#D403#,'1',x"06");
		dma(16#D402#,'1',x"00");
		dma(16#D016#,'1',x"2F");
		dma(16#D017#,'1',x"3F");
		dma(16#D018#,'1',x"00");
		dma(16#D019#,'1',x"1F");
		dma(16#D409#,'1',x"E0");
		dma(16#D401#,'1',x"02");
		dma(16#D400#,'1',x"22");
		clocks(cycle_length*114);
		compare <= '1';
		wait until rising_edge(vsb);
		wait until rising_edge(vsb);
		compare <= '0';
		clocks(2);
		report "menu: clocks different " & integer'image(different) & ", lit " & integer'image(lit) & ", counted " & integer'image(count-count0) & ", wrong writes " & integer'image(bad);
		assert different=0 and lit>10000 report "failure: the menu's picture" severity failure;
		assert count=count0 and bad=0 report "failure: something changed while the menu was there" severity failure;
		dma(16#D64A#,'0');
		assert qb=x"00" report "failure: collisions " & to_hstring(qb) severity failure;

		-- pauses at any time, with ANTIC's screen on
		for i in 1 to 1500 loop
			halt <= '0';
			clocks(1+random(120));
			halt <= '1';
			clocks(1+random(60));
		end loop;
		halt <= '0';
		count0 := count;
		overlay0 := overlay;
		clocks(cycle_length*114*30);
		report "after " & integer'image(count0) & " counts and 1500 pauses: counted " & integer'image(count-count0) & ", wrong writes " & integer'image(bad);
		assert count>count0+100 and bad=0 report "failure: the program doesn't go on as before" severity failure;
		wait until rising_edge(vsb);
		overlay0 := overlay;
		clocks(cycle_length*114*80);
		report "overlay " & integer'image(overlay-overlay0);
		assert overlay-overlay0>5*160*cycle_length/2 report "failure: the overlay isn't back" severity failure;
		report "note: passed";
		finish;
	end process;
end sim;
